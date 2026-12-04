# CODEBASE_TRUTH

r16 community loop entry, and nothing else is the movement queue:

- `scripts/phase1/Phase1Actions.gd`: `_route`, `NODES`, `LINKS`, `_path`, `_tick_run`, `arrived`, `begin_pet`
- `scripts/phase1/PetAgent.gd`
- `scripts/autoload/CommunityManager.gd`
- `scripts/autoload/Phase1.gd` `_on_arrived` (keep; do not delete)
- `scripts/phase1/Phase1World.gd` plus Workstation, PlanterBox, CookingStove, StorageCrate, FoodBowl
- `scripts/phase1/Phase1Hud.gd`
- `pet_registry` via `scripts/phase1/Phase1Registry.gd` and `scripts/phase1/PetData.gd`
- `data/phase1_community.json`
- `tools/pre_qa_check.py`
- contract: `docs/r16-接口契約.md`

Bowl art `prop_food_bowl.glb` sits at Vector3(348, 0, 4). Eat stand is Vector3(348, 0, 16).
Bed stand is bed + (10, 0, 12).
CarryAnchor.position = (0, 48, 0). CarrySprite.pixel_size = 0.55, BILLBOARD_FIXED_Y, centered.
Personality display is 勤力 / 懶散 / 黐人.
Select ring: pixel_size 0.42, X rotation -90, no billboard, Y=1. 團絨 footprint is 31.5 wu (side-idle opaque 45 px × pixel_size 1 × scale 0.7). scale = (1.171875, 1, 2.34375) so the flat 64×32 reads as that circle.

Forbidden for this loop: `Main.gd` `walk_path` as a movement queue (texture path only); `Walker.gd` movement; NavigationRegion3D / NavigationAgent3D / NavigationServer3D; `play_feed` temporary bowls; button-direct care; stove completion using `sfx_feed_meal`.
Do not wire `sfx_garden_water_loop`, `sfx_pet_pat`, or `sfx_ui_card_open` until Kurt ear-approves the reel.
