class_name DfSurfaces
extends RefCounted

# dfgk packages/core/src/physics/surfaces.ts: what a level says about a
# surface, read off the collision object a query met.
#
# Tags belong to the COLLISION OBJECT. A visual mesh need not even exist when a
# sweep consults them. A dfgk-ported level stores them as DfLevelData.META_TAGS
# on the body; a level authored for the ME player puts the body in the
# same-named group (the ME Probes read the groups). Either is honoured, so the
# df player reads the same surfaces in both kinds of level.

const NO_INTERACTION := &"no_interaction"
const SOFT_LANDING := &"soft_landing"
const UNCONTROLLED_SLIDE := &"uncontrolled_slide"

static func has_tag(body: Object, tag: StringName) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if body.has_meta(DfLevelData.META_TAGS):
		for value in body.get_meta(DfLevelData.META_TAGS):
			if StringName(value) == tag:
				return true
	return body is Node and (body as Node).is_in_group(tag)
