class_name Workstation
extends Node3D
## A lockable stand. Reserve before leaving. Release on finish.
## A carried crop is not dropped here; the pet keeps it until delivery.

var station_id := ""
var kind := ""
var reserved_by := ""
var reserved_since := 0.0
var focus_point := Vector3.ZERO
var interaction_point := Vector3.ZERO


func setup_world(id: String, station_kind: String, focus: Vector3, stand: Vector3) -> void:
	station_id = id
	kind = station_kind
	name = "Station_%s" % id
	global_position = focus
	focus_point = focus
	interaction_point = stand


func reserve(pet_id: String) -> bool:
	if reserved_by != "" and reserved_by != pet_id:
		return false
	reserved_by = pet_id
	reserved_since = Time.get_ticks_msec() / 1000.0
	var town := get_node_or_null("/root/CommunityManager")
	if town:
		town.call("note_reserve", station_id, pet_id, "reserve")
	return true


func release(pet_id: String) -> void:
	if reserved_by != pet_id:
		return
	reserved_by = ""
	var town := get_node_or_null("/root/CommunityManager")
	if town:
		town.call("note_reserve", station_id, pet_id, "release")


func is_free_for(pet_id: String) -> bool:
	return reserved_by == "" or reserved_by == pet_id
