class_name DfLevelData
extends RefCounted

# The level data a dfgk-ported level carries beside its geometry, and where it
# is kept. Data only: nothing here behaves.
#
# ENGINE-NEUTRAL SHAPES. Every record is a Dictionary of numbers, strings,
# Vector3 and Transform3D stored as node metadata, with dfgk's own TypeScript
# field names (packages/parkour/src/mods/lines/path.ts InterestLine,
# packages/parkour/src/level-rules.ts TriggerZone, packages/core SurfaceTag),
# so a level authored here can be written out for dfgk without translating
# names. DO NOT replace a record with a Resource subclass or a typed node
# property: an exporter would then need this project's scripts to read it.
#
# Every record is in WORLD metres, Y up, facing -Z, the same convention as
# dfgk. A record that dfgk keeps in a placed part's own frame (zones, water)
# carries that frame as `frame` instead of being flattened, because its box is
# oriented with the part.
#
# LINE  (META_LINE on a Node3D in GROUP_LINES; dfgk InterestLine)
#   kind: String          "ladder" | "balance" | "swing" | "ledge" | "zipline"
#   points: Array[Vector3] world. Ladders run bottom to top, cables in travel
#                         order. Walking lines (balance, ledge) are at sole
#                         height, hanging lines (swing, zipline) at hand height.
#   front: Vector3        horizontal, points OUT from the wall (ladder: toward
#                         the climber; ledge: away from the wall walked along).
#                         Defaults to (0, 0, 1) when absent.
#   reach: float          optional; dfgk's per-kind default when absent
#                         (ladder 0.65, balance 0.52, swing 1, ledge 0.52,
#                         zipline 1.15).
#   spacing: float        optional, ladder rung spacing.
#   wallDistance: float   optional, ledge: walking line to finished wall face.
#   narrowSpace: bool     optional, ledge only: held sideways until there is
#                         room to stand.
#   The node also has an InterestLine child built from the same record, so the
#   ME player can use the apparatus. That child follows PKG's conventions
#   (front() is the node's -Z and means the opposite thing on a ledge); read
#   the record, not the child, from df code.
#
# ZONE  (META_ZONE on an Area3D in GROUP_ZONES; dfgk TriggerZone)
#   frame: Transform3D    the placing part's frame; min/max are in it.
#   min, max: Vector3
#   damage: float         optional, on entry; repeats every `interval` s.
#   interval: float       optional.
#   lethal: bool          optional.
#   disables: Array[String] optional, move names refused while inside.
#   checkpoint: Dictionary optional {feet: Vector3 world, yaw: float world,
#                         displayName: String, index: int}.
#   The Area3D itself is the PKG volume that gives the ME player the same rule
#   (Checkpoint, DeathVolume, ModifierVolume, DfDamageZone).
#
# WATER (META_WATER on a Node3D in GROUP_WATER; dfgk Part.water)
#   frame: Transform3D, minX, maxX, minZ, maxZ: float (in frame), surface: float
#   (in frame). dfgk samples water as a function; every arena pool is this
#   rectangle, so the rectangle is what is stored.
#
# SURFACE TAGS  (META_TAGS on a collision body, plus the same-named groups that
#   Probes reads): Array[String] of "no_interaction" | "soft_landing" |
#   "uncontrolled_slide".
#
# BUTTON (META_BUTTON on a Node3D in GROUP_BUTTONS; dfgk InteractionButton)
#   center: Vector3 world, centre of the front face; yaw: float, faces
#   (sin yaw, 0, cos yaw); label, accent: String; width, height, padding,
#   reach: float; action: String; plus the action's own fields
#   ("travel": groups: Array[String]; "return"; "impact": shot: int;
#   "ragdoll_test": test: int; "ragdoll_height": height: float;
#   "ragdoll_model": scale: float).
#
# TRAVEL LIGHT (META_TRAVEL_LIGHT on a MeshInstance3D in GROUP_TRAVEL_LIGHTS)
#   name: String (the travel entry it belongs to), accent: String. Lit while
#   that group is shown; the empty name while none is.
#
# COURSE (META_COURSE on each child of the level's "Courses" node)
#   name, label: String; exits: Array[Vector3] world feet of each return panel
#   (a course's own start and retry points).
#
# TRAVEL (META_TRAVEL on the level root): Array of {name, label} in the travel
#   panels' order. An empty name is "clear the field".
#
# ROUTE CUE (META_CUE on a MeshInstance3D in GROUP_CUES; dfgk RouteCues.mark)
#   hex: String, from, to: Vector3 world. Trims sharing one mark share one
#   material, so lighting it lights all of them.

const META_LINE := &"df_line"
const META_ZONE := &"df_zone"
const META_WATER := &"df_water"
const META_TAGS := &"df_tags"
const META_BUTTON := &"df_button"
const META_COURSE := &"df_course"
const META_TRAVEL := &"df_travel"
const META_CUE := &"df_cue"
const META_TRAVEL_LIGHT := &"df_travel_light"

const GROUP_LINES := &"df_lines"
const GROUP_ZONES := &"df_zones"
const GROUP_WATER := &"df_water"
const GROUP_BUTTONS := &"df_buttons"
const GROUP_CUES := &"df_route_cues"
const GROUP_TRAVEL_LIGHTS := &"df_travel_lights"
