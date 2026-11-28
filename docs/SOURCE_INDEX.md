# 产品源码索引

2026-11-28 快照保护：[CheckpointValidation](../patch/scripts/coop/checkpoint_validation.gd) 核对原库存/仓库捕获完整性和全部已访问地图扩展；MPSaves 在写入与读档前调用，CheckpointStore 轮换备份时保留有效业务档。PartyLife 修正旅行倒地一次性应用与铜绿复活姿态。当前 193 产品输入以 [本轮证据](../metadata/release-review-26923420.json) 为准。


2026-11-28 敌人压力入口：[EnemyPressure](../patch/scripts/coop/enemy_pressure.gd)、[Rules](../patch/scripts/coop/enemy_pressure_rules.gd)。LevelInjector 注册；SceneBarrier 初始化与到场 ACK；NpcNet 应用倍率并等待新增实体就绪；CampaignItems 拒绝新增怪资源请求。产品清单以[本轮指纹](../metadata/enemy-pressure-26923420.json)为准。


新增死亡链入口：[PartyLife](../patch/scripts/coop/party_life.gd)（Bootstrap 注册，房主生命周期）；[TransformationCircleMP](../patch/scripts/mp/world/transformation_circle_mp.gd)（原注入路径覆盖，保存来源）；[MPSaves](../patch/scripts/mp/session/mp_saves.gd)（完整复活档提交与整队恢复）。当前 158 项产品覆盖的字节清单见 [验收增量](../metadata/altar-revival-26923420.json)。

`patch/` 的相对路径就是覆盖的 `res://` 路径。这张历史索引的 143 个文件来自最初冻结的候选；现版文件以仓库的 patch 目录为准；下表同时指出原游戏索引是否存在对应原资源。`新增`通常由 bootstrap、autoload、LevelInjector 或场景资源引用接入，不代表单独启动。具体职责见 [架构](architecture.md)。

| 文件 | 接入类型 |
| --- | --- |
| [project.godot](../patch/project.godot) | 原路径覆盖 |
| [scenes/mp/player/mp_player_body.tscn](../patch/scenes/mp/player/mp_player_body.tscn) | 新增Mod资源 |
| [scripts/clock.gd](../patch/scripts/clock.gd) | 原路径覆盖 |
| [scripts/coop/abyss_truth_sequence.gd](../patch/scripts/coop/abyss_truth_sequence.gd) | 新增Mod资源 |
| [scripts/coop/acolyte_local_commands.gd](../patch/scripts/coop/acolyte_local_commands.gd) | 新增Mod资源 |
| [scripts/coop/acolyte_red_elixir_transactions.gd](../patch/scripts/coop/acolyte_red_elixir_transactions.gd) | 新增Mod资源 |
| [scripts/coop/afflicted_elixir_transactions.gd](../patch/scripts/coop/afflicted_elixir_transactions.gd) | 新增Mod资源 |
| [scripts/coop/alchemy_install_transactions.gd](../patch/scripts/coop/alchemy_install_transactions.gd) | 新增Mod资源 |
| [scripts/coop/apartment_party_phase.gd](../patch/scripts/coop/apartment_party_phase.gd) | 新增Mod资源 |
| [scripts/coop/bootstrap.gd](../patch/scripts/coop/bootstrap.gd) | 新增Mod资源 |
| [scripts/coop/boss_loot.gd](../patch/scripts/coop/boss_loot.gd) | 新增Mod资源 |
| [scripts/coop/campaign_admission.gd](../patch/scripts/coop/campaign_admission.gd) | 新增Mod资源 |
| [scripts/coop/campaign_test_driver.gd](../patch/scripts/coop/campaign_test_driver.gd) | 新增Mod资源 |
| [scripts/coop/checkpoint_store.gd](../patch/scripts/coop/checkpoint_store.gd) | 新增Mod资源 |
| [scripts/coop/community_party_phase.gd](../patch/scripts/coop/community_party_phase.gd) | 新增Mod资源 |
| [scripts/coop/dark_altar_transactions.gd](../patch/scripts/coop/dark_altar_transactions.gd) | 新增Mod资源 |
| [scripts/coop/ending_sequence.gd](../patch/scripts/coop/ending_sequence.gd) | 新增Mod资源 |
| [scripts/coop/gehenna_state.gd](../patch/scripts/coop/gehenna_state.gd) | 新增Mod资源 |
| [scripts/coop/judgement_sequence.gd](../patch/scripts/coop/judgement_sequence.gd) | 新增Mod资源 |
| [scripts/coop/lan_auth.gd](../patch/scripts/coop/lan_auth.gd) | 新增Mod资源 |
| [scripts/coop/loading_connection_guard.gd](../patch/scripts/coop/loading_connection_guard.gd) | 新增Mod资源 |
| [scripts/coop/mod_version.gd](../patch/scripts/coop/mod_version.gd) | 新增Mod资源 |
| [scripts/coop/narrative_journal.gd](../patch/scripts/coop/narrative_journal.gd) | 新增Mod资源 |
| [scripts/coop/offering_slot.gd](../patch/scripts/coop/offering_slot.gd) | 新增Mod资源 |
| [scripts/coop/offering_transactions.gd](../patch/scripts/coop/offering_transactions.gd) | 新增Mod资源 |
| [scripts/coop/owl_party_phase.gd](../patch/scripts/coop/owl_party_phase.gd) | 新增Mod资源 |
| [scripts/coop/prophecy_vision_queue.gd](../patch/scripts/coop/prophecy_vision_queue.gd) | 新增Mod资源 |
| [scripts/coop/prototype_body.gd](../patch/scripts/coop/prototype_body.gd) | 新增Mod资源 |
| [scripts/coop/purchase_coordinator.gd](../patch/scripts/coop/purchase_coordinator.gd) | 新增Mod资源 |
| [scripts/coop/quest_consumption.gd](../patch/scripts/coop/quest_consumption.gd) | 新增Mod资源 |
| [scripts/coop/recovery_panel.gd](../patch/scripts/coop/recovery_panel.gd) | 新增Mod资源 |
| [scripts/coop/rescue_coordinator.gd](../patch/scripts/coop/rescue_coordinator.gd) | 新增Mod资源 |
| [scripts/coop/reward_ledger.gd](../patch/scripts/coop/reward_ledger.gd) | 新增Mod资源 |
| [scripts/coop/room_sequence.gd](../patch/scripts/coop/room_sequence.gd) | 新增Mod资源 |
| [scripts/coop/rope_consumption.gd](../patch/scripts/coop/rope_consumption.gd) | 新增Mod资源 |
| [scripts/coop/scene_barrier.gd](../patch/scripts/coop/scene_barrier.gd) | 新增Mod资源 |
| [scripts/coop/shop_hud.gd](../patch/scripts/coop/shop_hud.gd) | 新增Mod资源 |
| [scripts/coop/spawn_placement.gd](../patch/scripts/coop/spawn_placement.gd) | 新增Mod资源 |
| [scripts/coop/story_transition_policy.gd](../patch/scripts/coop/story_transition_policy.gd) | 新增Mod资源 |
| [scripts/coop/survivor_rig.gd](../patch/scripts/coop/survivor_rig.gd) | 新增Mod资源 |
| [scripts/coop/team_wallet.gd](../patch/scripts/coop/team_wallet.gd) | 新增Mod资源 |
| [scripts/coop/transition_gate.gd](../patch/scripts/coop/transition_gate.gd) | 新增Mod资源 |
| [scripts/coop/travel_coordinator.gd](../patch/scripts/coop/travel_coordinator.gd) | 新增Mod资源 |
| [scripts/coop/valve_transactions.gd](../patch/scripts/coop/valve_transactions.gd) | 新增Mod资源 |
| [scripts/coop/wallet_corpse_loot.gd](../patch/scripts/coop/wallet_corpse_loot.gd) | 新增Mod资源 |
| [scripts/coop/wallet_event_item.gd](../patch/scripts/coop/wallet_event_item.gd) | 新增Mod资源 |
| [scripts/coop/wallet_greed.gd](../patch/scripts/coop/wallet_greed.gd) | 新增Mod资源 |
| [scripts/coop/wallet_mannequin.gd](../patch/scripts/coop/wallet_mannequin.gd) | 新增Mod资源 |
| [scripts/coop/wallet_owlman.gd](../patch/scripts/coop/wallet_owlman.gd) | 新增Mod资源 |
| [scripts/coop/water_machine_transactions.gd](../patch/scripts/coop/water_machine_transactions.gd) | 新增Mod资源 |
| [scripts/coop/world_readiness.gd](../patch/scripts/coop/world_readiness.gd) | 新增Mod资源 |
| [scripts/door_teleport.gd](../patch/scripts/door_teleport.gd) | 原路径覆盖 |
| [scripts/events/event_message.gd](../patch/scripts/events/event_message.gd) | 原路径覆盖 |
| [scripts/lock_heart.gd](../patch/scripts/lock_heart.gd) | 原路径覆盖 |
| [scripts/mp/npc/abomination_mp.gd](../patch/scripts/mp/npc/abomination_mp.gd) | 原路径覆盖 |
| [scripts/mp/npc/npc_net.gd](../patch/scripts/mp/npc/npc_net.gd) | 原路径覆盖 |
| [scripts/mp/npc/vicar_mp.gd](../patch/scripts/mp/npc/vicar_mp.gd) | 原路径覆盖 |
| [scripts/mp/session/item_gifts.gd](../patch/scripts/mp/session/item_gifts.gd) | 原路径覆盖 |
| [scripts/mp/session/level_injector.gd](../patch/scripts/mp/session/level_injector.gd) | 原路径覆盖 |
| [scripts/mp/session/mp_player_body.gd](../patch/scripts/mp/session/mp_player_body.gd) | 原路径覆盖 |
| [scripts/mp/session/mp_saves.gd](../patch/scripts/mp/session/mp_saves.gd) | 原路径覆盖 |
| [scripts/mp/session/mp_session.gd](../patch/scripts/mp/session/mp_session.gd) | 原路径覆盖 |
| [scripts/mp/session/remote_player.gd](../patch/scripts/mp/session/remote_player.gd) | 原路径覆盖 |
| [scripts/mp/session/revive_trigger.gd](../patch/scripts/mp/session/revive_trigger.gd) | 原路径覆盖 |
| [scripts/mp/session/scoreboard.gd](../patch/scripts/mp/session/scoreboard.gd) | 原路径覆盖 |
| [scripts/mp/session/shared_items.gd](../patch/scripts/mp/session/shared_items.gd) | 原路径覆盖 |
| [scripts/mp/session/shared_progress.gd](../patch/scripts/mp/session/shared_progress.gd) | 原路径覆盖 |
| [scripts/mp/session/steam_lobby.gd](../patch/scripts/mp/session/steam_lobby.gd) | 原路径覆盖 |
| [scripts/mp/session/viewmodel_arms.gd](../patch/scripts/mp/session/viewmodel_arms.gd) | 原路径覆盖 |
| [scripts/mp/ui/lobby_panel.gd](../patch/scripts/mp/ui/lobby_panel.gd) | 原路径覆盖 |
| [scripts/mp/world/abyss2_ambush_trigger_mp.gd](../patch/scripts/mp/world/abyss2_ambush_trigger_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/abyss2_release_event_mp.gd](../patch/scripts/mp/world/abyss2_release_event_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/abyss_truth_area.gd](../patch/scripts/mp/world/abyss_truth_area.gd) | 新增Mod资源 |
| [scripts/mp/world/abyss_truth_door.gd](../patch/scripts/mp/world/abyss_truth_door.gd) | 新增Mod资源 |
| [scripts/mp/world/afflicted_mp.gd](../patch/scripts/mp/world/afflicted_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/cave1_intro_dolores_mp.gd](../patch/scripts/mp/world/cave1_intro_dolores_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/cave1_intro_fall_mp.gd](../patch/scripts/mp/world/cave1_intro_fall_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/cave1_intro_spatial_mp.gd](../patch/scripts/mp/world/cave1_intro_spatial_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/cave1_intro_trigger_mp.gd](../patch/scripts/mp/world/cave1_intro_trigger_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/clock_mp.gd](../patch/scripts/mp/world/clock_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/cultist_acolyte_mp.gd](../patch/scripts/mp/world/cultist_acolyte_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/door_teleport_void_mp.gd](../patch/scripts/mp/world/door_teleport_void_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/elevator_mp.gd](../patch/scripts/mp/world/elevator_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/garden_corpse_interact_mp.gd](../patch/scripts/mp/world/garden_corpse_interact_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/masked_fear_mp.gd](../patch/scripts/mp/world/masked_fear_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/masked_servant_mp.gd](../patch/scripts/mp/world/masked_servant_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/masked_sorrow_mp.gd](../patch/scripts/mp/world/masked_sorrow_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/net_pickups.gd](../patch/scripts/mp/world/net_pickups.gd) | 原路径覆盖 |
| [scripts/mp/world/net_world_state.gd](../patch/scripts/mp/world/net_world_state.gd) | 原路径覆盖 |
| [scripts/mp/world/occult_ring_mp.gd](../patch/scripts/mp/world/occult_ring_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/pickup_mp.gd](../patch/scripts/mp/world/pickup_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/prop_alchemy_altar_mp.gd](../patch/scripts/mp/world/prop_alchemy_altar_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_antique_chest_mp.gd](../patch/scripts/mp/world/prop_antique_chest_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_contraption_occult_spin_mp.gd](../patch/scripts/mp/world/prop_contraption_occult_spin_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_incense_mp.gd](../patch/scripts/mp/world/prop_incense_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_laptop_mp.gd](../patch/scripts/mp/world/prop_laptop_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_lighthouse_seed_mp.gd](../patch/scripts/mp/world/prop_lighthouse_seed_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_offering_altar_mp.gd](../patch/scripts/mp/world/prop_offering_altar_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/prop_parking_generator_mp.gd](../patch/scripts/mp/world/prop_parking_generator_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/prop_pressure_plate_platform_mp.gd](../patch/scripts/mp/world/prop_pressure_plate_platform_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_puzzle_psyche_mp.gd](../patch/scripts/mp/world/prop_puzzle_psyche_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_puzzle_stele_control_mp.gd](../patch/scripts/mp/world/prop_puzzle_stele_control_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_puzzle_stele_mp.gd](../patch/scripts/mp/world/prop_puzzle_stele_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_vertical_platform_mp.gd](../patch/scripts/mp/world/prop_vertical_platform_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/prop_water_level_machine_mp.gd](../patch/scripts/mp/world/prop_water_level_machine_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/puzzle_incense_mp.gd](../patch/scripts/mp/world/puzzle_incense_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/rope_access_descent_mp.gd](../patch/scripts/mp/world/rope_access_descent_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/sequence_abyss_truth_mp.gd](../patch/scripts/mp/world/sequence_abyss_truth_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/sequence_blame_mp.gd](../patch/scripts/mp/world/sequence_blame_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/sequence_chapel_mp.gd](../patch/scripts/mp/world/sequence_chapel_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/sequence_slaughter_memories_mp.gd](../patch/scripts/mp/world/sequence_slaughter_memories_mp.gd) | 原路径覆盖 |
| [scripts/mp/world/sewer2a_camera_adapter.gd](../patch/scripts/mp/world/sewer2a_camera_adapter.gd) | 新增Mod资源 |
| [scripts/mp/world/travel_confirm.gd](../patch/scripts/mp/world/travel_confirm.gd) | 原路径覆盖 |
| [scripts/mp/world/valve_control_mp.gd](../patch/scripts/mp/world/valve_control_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/valve_spin_mp.gd](../patch/scripts/mp/world/valve_spin_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/venue_fear_trigger_mp.gd](../patch/scripts/mp/world/venue_fear_trigger_mp.gd) | 新增Mod资源 |
| [scripts/mp/world/venue_wrath_mp.gd](../patch/scripts/mp/world/venue_wrath_mp.gd) | 新增Mod资源 |
| [scripts/npc/mannequin7.gd](../patch/scripts/npc/mannequin7.gd) | 原路径覆盖 |
| [scripts/npc/vicar.gd](../patch/scripts/npc/vicar.gd) | 原路径覆盖 |
| [scripts/player/player.gd](../patch/scripts/player/player.gd) | 原路径覆盖 |
| [scripts/props/prop_contraption_occult_spin.gd](../patch/scripts/props/prop_contraption_occult_spin.gd) | 原路径覆盖 |
| [scripts/props/prop_dark_altar.gd](../patch/scripts/props/prop_dark_altar.gd) | 原路径覆盖 |
| [scripts/props/prop_gramophone.gd](../patch/scripts/props/prop_gramophone.gd) | 原路径覆盖 |
| [scripts/props/prop_offering_altar.gd](../patch/scripts/props/prop_offering_altar.gd) | 原路径覆盖 |
| [scripts/props/prop_puzzle_psyche.gd](../patch/scripts/props/prop_puzzle_psyche.gd) | 原路径覆盖 |
| [scripts/puzzle_incense.gd](../patch/scripts/puzzle_incense.gd) | 原路径覆盖 |
| [scripts/scenes/scene_abyss4.gd](../patch/scripts/scenes/scene_abyss4.gd) | 原路径覆盖 |
| [scripts/scenes/scene_apartment1.gd](../patch/scripts/scenes/scene_apartment1.gd) | 原路径覆盖 |
| [scripts/scenes/scene_cave_spook.gd](../patch/scripts/scenes/scene_cave_spook.gd) | 原路径覆盖 |
| [scripts/scenes/scene_community_center.gd](../patch/scripts/scenes/scene_community_center.gd) | 原路径覆盖 |
| [scripts/scenes/scene_ending.gd](../patch/scripts/scenes/scene_ending.gd) | 原路径覆盖 |
| [scripts/scenes/scene_gehenna.gd](../patch/scripts/scenes/scene_gehenna.gd) | 原路径覆盖 |
| [scripts/scenes/scene_owl_room.gd](../patch/scripts/scenes/scene_owl_room.gd) | 原路径覆盖 |
| [scripts/scenes/scene_slaughterhouse4.gd](../patch/scripts/scenes/scene_slaughterhouse4.gd) | 原路径覆盖 |
| [scripts/scenes/shader_warmup.gd](../patch/scripts/scenes/shader_warmup.gd) | 原路径覆盖 |
| [scripts/sequence/sequence_chapel.gd](../patch/scripts/sequence/sequence_chapel.gd) | 原路径覆盖 |
| [scripts/steamworks.gd](../patch/scripts/steamworks.gd) | 原路径覆盖 |
| [scripts/transformation_circle.gd](../patch/scripts/transformation_circle.gd) | 原路径覆盖 |
| [scripts/triggers/trigger_area_paranormal.gd](../patch/scripts/triggers/trigger_area_paranormal.gd) | 原路径覆盖 |
| [scripts/util.gd](../patch/scripts/util.gd) | 原路径覆盖 |
| [scripts/vgui/esc_panel.gd](../patch/scripts/vgui/esc_panel.gd) | 原路径覆盖 |
| [scripts/vgui/loading.gd](../patch/scripts/vgui/loading.gd) | 原路径覆盖 |
| [scripts/vgui/menu/button_menu_resume.gd](../patch/scripts/vgui/menu/button_menu_resume.gd) | 原路径覆盖 |

## 2026-11-28 独立构筑经济新增入口

同日固定队伍补充：`CampaignItems` 的个人搜刮轮次、已领标记和跨场景待选暗球；`ItemGifts` 的死者背包列表、原物转移与装备槽清理；`ReviveTrigger` 按倒地/死亡区分救援和搜取。见 [规则及测试边界](game/固定队伍搜刮与尸体取物.md)。

- `coop/item_policy.gd`：按真实资源类区分首次装备、逐人物资、货币和特殊世界物品，避免原资源缺省类别误判。
- `coop/campaign_items.gd`：来源/固定随机结果/逐人领取/暗球/脚本奖励/回执故障恢复；世界与个人快照接口。
- `coop/team_wallet.gd`、`purchase_coordinator.gd`：v2 个人双货币、商店资格/库存、旧余额迁移和转账。
- `coop/personal_dark_orb.gd`、`personal_alchemy_resource.gd`、`personal_servant.gd`、`personal_vending*.gd`：个人成长/资源与原场景交互接线。
- `mp/world/prop_alchemy_altar_mp.gd`：工作台材料安装与制作个人化。
- `mp/world/pickup_mp.gd`、`net_pickups.gd`、`loot_table.gd`、`wallet_event_item.gd`、`wallet_corpse_loot.gd`：固定、随机、脚本、尸体及玩家转移来源隔离。
- `shared_items.gd` / `shared_progress.gd`：装备首次资格与满包待领；知识、二级符号和共享关键物同步，排除货币及个人暗球负担。
- `tutorial_presenter.gd` / `narrative_journal.gd` / `team_chat.gd`：本人领取介绍、共享知识介绍、NPC 实时文字与赠币命令。
- `tests/drivers/scripts/coop/economy_case.gd`：私有原引擎验收，必须与产品发布隔离。规则/已测范围见 [专题](game/独立构筑经济收尾.md)。
