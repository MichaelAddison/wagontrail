class_name Gait
## Swings the separate leg and arm parts that the Blender models export.

const PHASE := {"LegFL": 0.0, "LegBR": 0.4, "LegFR": PI, "LegBL": PI + 0.4,
	"LegL": 0.0, "LegR": PI, "ArmL": PI, "ArmR": 0.0}


static func limbs(model: Node) -> Dictionary:
	var out := {}
	for part: String in PHASE:
		var node := model.find_child(part, true, false)
		if node:
			out[part] = node
	return out


static func swing(parts: Dictionary, phase: float, amount: float) -> void:
	for part: String in parts:
		parts[part].rotation.x = sin(phase + PHASE[part]) * amount
