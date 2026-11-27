extends RefCounted
## Localized technical notes for the gallery's expandable panel.

const Loc := preload("res://scripts/i18n/loc.gd")
const Config := preload("res://scripts/battle/battle_config.gd")
const Sim := preload("res://scripts/battle/battle_sim.gd")
const Ultimate := preload("res://scripts/battle/ultimate_patterns.gd")

const VISUALS := {
	"cleave": ["沿身前划出宽弧，刀痕对应近战覆盖方向。", "A broad slash marks the direction covered by the swing."],
	"thrust": ["刺击集中在身前狭长的方向，侧面留有空位。", "A narrow forward strike leaves space to either side."],
	"spin": ["环形动作扫过施法者周围，靠近时才会进入攻击范围。", "A circular swing covers the space around the caster."],
	"combo": ["攻击分段出现。后续每一段都会重新检查目标是否仍在范围内。", "Strikes appear in separate beats. Each beat checks whether the target is still in reach."],
	"dash": ["起手提示冲刺方向。攻击沿冲刺路径判定。", "The windup indicates the dash direction. Hits are checked along the charge path."],
	"fan": ["弹道向两翼散开。靠近扇面交汇处时，更容易被多发命中。", "Shots spread out to either side. Staying near their origin makes multiple hits more likely."],
	"stagger": ["弹道错开节拍射出，落点仍由每一发独立判定。", "Shots leave in staggered beats and land independently."],
	"burst": ["弹道按节拍连续发射，每发分别命中。", "A timed burst fires individual shots that hit separately."],
	"fork": ["留意主弹在半途的分裂闪光，分叉后可沿两翼的弹道判断走位。", "Watch for the flash where the main shot splits and follow each side path."],
	"return": ["飞出的弹道会转弯折返，两段都要留意行进方向。", "The projectile curves back. Watch the direction of the outward and returning paths."],
	"ricochet": ["弹道撞到场边时改变方向，折返后的路径仍可命中。", "The projectile changes direction at the wall and can still hit on the rebound."],
	"homing": ["弹道在飞行中逐渐转向，拐弯轨迹能看出它的追踪方向。", "The projectile turns in flight. Its curved trail shows where it is steering."],
	"curve": ["弧形弹道先偏转再前进，留意弯曲轨迹。", "The shot bends as it travels. Follow its curved trail."],
	"wave": ["波前沿地面向前推进，命中取决于波前经过的位置。", "The wave advances across the ground and hits along its path."],
	"dart": ["实体弹道飞向目标，可以沿飞行方向躲开。", "The visible projectile travels toward the target along a dodgeable path."],
	"beam": ["预警线标出出光方向，出线可躲开；遇到另一束光时交点会出现对波。", "The warning marks where the beam fires. Crossing beams can clash."],
	"ribbon": ["亮水带先铺开再收回，收回时仍踩在水带上才会被拉近。", "The water ribbon spreads and retracts. Only targets still in its lane are pulled."],
	"bomb": ["先标落点，延迟后才在圆形范围内结算。", "A ground marker shows where the delayed circular impact will land."],
	"breath": ["吐息沿扇面持续扫过，命中只发生在当前覆盖的方向。", "A sustained cone sweeps across the arena and hits along its current angle."],
	"shell_spin": ["收壳后不断旋转，贴近壳体有可能连续受击。", "The caster spins inside its shell, repeatedly striking nearby enemies."],
	"orbiting_blades": ["刀刃沿周身回转，效果持续期间可多次命中近处目标。", "Blades orbit the caster and repeatedly threaten nearby targets."],
	"body_drop": ["起跳后在落点砸地，以落地冲击判定命中。", "The leap sets up a body slam at the landing point."],
	"rebound_combo": ["施法者在目标附近交替换位，每次折返各判定一击。", "The caster alternates sides around the target, with a separate hit on each pass."],
	"copy_echo": ["本体先击，随后复制出的身影沿原攻击区域接力。", "The caster strikes first, then the copy follows up in the marked area."],
	"tail_wave": ["摆尾带出宽扇形浪花，后续水花沿同一方向展开。", "A tail sweep sends a broad fan of water along the marked direction."],
	"fox_fire": ["火团先在周身分散，再转向追击，留意侧面来弹。", "Flames form around the caster and turn toward the target from different sides."],
	"ward": ["施法后目标身上会出现护盾，受击时可观察护盾反馈。", "A ward appears on the recipient and reacts when they are hit."],
	"toss": ["近身抓取后升空，落地时才结算重击。", "The target is grabbed up close, lifted and hit on landing."],
	"spikes": ["地面落点会依次亮起，尖刺或落雷随节拍分段出现。", "Ground markers light in sequence before the individual impacts."],
	"quake": ["地裂沿预警范围依次抬起，避开后续落点可以少吃伤害。", "The ground erupts in stages across the warning. Each later impact can be avoided."],
	"storm": ["范围内分段爆发，离开当前覆盖区域可以减少后续受击。", "The area pulses in stages. Leaving it avoids subsequent hits."],
	"ring": ["攻击从中心向外扩散，留意亮起的环带。", "The attack expands outward. Watch for the active ring."],
	"delayed": ["标记处先蓄力，再按节拍出现落点效果。", "The marked area charges up before the timed impact."],
	"orb": ["能量向标记处聚拢，随后在落点爆开。", "Energy gathers at the marker before the impact."],
	"channel": ["光束会持续一段时间，每次伤害判定各自结算。", "The beam persists and checks damage at separate intervals."],
	"laser": ["高亮束线显示光束的当前路径，持续期间要跟着变化走位。", "The bright beam shows its current path as it fires."],
	"cannon": ["短暂停顿后发射一发重弹，重弹到达对手时才结算命中。", "A charge releases one heavy shot that hits when it reaches the target."],
	"healing": ["治疗效果出现在被回复的单位或治疗区内。", "Healing appears on the recipient or inside the healing area."],
	"strike": ["出手时出现集中的冲击或斩痕，命中反馈紧跟释放。", "The release is followed immediately by its focused impact."],
}

const SPECIAL_VISUALS := {
	"adventure_stone_barricade": ["五块岩脊在身前抬起，碎石只在轻弹被截掉的位置飞出。", "Five stone slabs rise in front. Stone chips fly from each intercepted light shot."],
	"adventure_belly_block": ["卡比兽先撑开身体。碰撞那一侧的肚皮收缩，随后向外弹开两道波纹。", "Snorlax braces wide. The belly squashes on the side of contact before two ripples rebound."],
	"johto_entei_stomping_tantrum": ["看前爪抬起再踩地，裂纹从踩下的位置向外扩散。", "The forepaw lifts and stamps. Cracks spread from the point of contact."],
	"johto_ursaring_hammer_arm": ["举起的熊掌向下砸，命中时在对手脚下震出裂纹。", "The raised paw drops like a hammer. A hit cracks the ground beneath the opponent."],
	"canon_rock_throw@golem": ["三块岩石沿弧线腾空，地面的三个圆标出各自的伤害区。", "Three rocks arc up. Three ground circles mark their respective impact areas."],
	"johto_umbreon_mean_look": ["月亮伊布眼前先亮起，受减速的目标脚下留下眼形印记。", "Umbreon's eyes flash, then an eye-shaped mark stays at the slowed target's feet."],
	"johto_misdreavus_psybeam": ["紫色光带绕着光束前进。命中的对手会向两侧分出短暂残影。", "Violet strands coil around the beam. A damaging hit splits two brief afterimages off the target."],
	"johto_suicune_aurora_beam": ["青绿色与冰蓝色光带在白色束芯两侧摆动。", "Green and ice-blue aurora ribbons wave around a white core."],
	"canon_aqua_ring@vaporeon": ["水流持续绕身，每次实际回血时水环亮一下。", "Water circles the recipient and lights up whenever they recover HP."],
	"canon_life_dew": ["实际回血时，水滴落向接受治疗的一方，在脚边散开小波纹。", "When HP is restored, drops fall onto the recipient and ripple beside their feet."],
	"hoenn_glint_counter": ["第一发把晶面撞出裂痕，第二发反弹后晶面碎开。", "The first reflection cracks the crystal. The second breaks it."],
	"hoenn_cloud_chimes": ["三枚音符分拍飞出。打断成功时，对手的蓄力亮光会骤停并裂成碎片；正常放完则完整播出原招式。", "Three notes fly on separate beats. An interruption shatters the target's windup glow, while a completed cast plays its full release."],
	"adventure_hoenn_plate_brace": ["正面重击点亮护盾的金色甲片，反撞命中时碎光随冲击向前飞。", "A heavy frontal hit lights the gold plates. The counter sends sparks forward on contact."],
	"hoenn_spore_patch": ["看五颗孢团分头落地。引爆一颗后，其他孢团仍留在原位。", "Watch for five separate pods. The other pods stay put when one bursts."],
	"hoenn_jaw_sweep": ["两排尖牙先张开，巨颚沿身前翻转，合拢时带出一记横甩。", "The fangs open, then the jaw swings around in front and snaps shut as it sweeps across."],
	"adventure_hoenn_jaw_grapple": ["先看到两排尖牙合拢，接着才是抓住后的侧摔。", "The fangs close before the sideways throw."],
	"hoenn_plate_backhand": ["钢甲亮边从身体一侧横扫到另一侧，边缘与矩形命中区对齐。", "A steel edge sweeps from one side to the other within the rectangular hit area."],
	"hoenn_cloud_hymn": ["四股龙卷风分三拍泛起回响。回复光点只在实际回血的队友身上亮。", "Four tornadoes echo on three beats. Healing motes appear over allies who recover HP."],
	"hoenn_tide_arc": ["蓝色水刃直飞，折返处水花亮起，冲回来的水刃偏青绿色。", "The blue outward blade splashes at the turn and comes back with a green edge."],
	"hoenn_fault_heave": ["岩片从对手脚边向内合拢，随后留下继续贴身出手的空档。", "Stone slabs close around the target's feet, leaving time for a close follow-up."],
	"hoenn_fault_march": ["先看地上的落点，再看岩剑的刃尖从上往下落进同一个圈。", "Watch the ground marker and the sword tip descend into that same area."],
	"hoenn_skybreak": ["烈空坐伸展身体保持攻击姿态，尾迹随飞行路线转弯。每一发光波前，眼部先闪一下。", "Rayquaza flies in an extended attack pose, with a wake that follows every turn. Its eye flashes before each ray."],
	"hoenn_sky_claw": ["三道亮刃同时伸长，弯刃收成锋利的尖端。", "Three long blades extend and taper to sharp tips."],
	"adventure_hoenn_air_coil": ["三条风带上下错叠，碎屑沿风流绕身移动。", "Three layered ribbons carry debris around the moving caster."],
	"hoenn_ocean_break": ["白色浪脊一路向外推，在已落地的木桶位置从两侧分过去。", "The white crest rolls outward and splits to pass a landed barrel on either side."],
	"adventure_hoenn_magma_vent": ["余火末段从地面抬起一截红边岩脊，被破坏时碎岩向外飞。", "A red-edged ridge rises late in the burn and breaks into flying stones when struck."],
	"hoenn_threefold_focus": ["青色第一拍向外推，紫色第二拍向内拉，第三拍收紧后重重爆开。", "The cyan first pulse moves out, the violet second pulse pulls in, and the third collapses into a heavy burst."],
	"hoenn_flowback_lane": ["去程和回程之间留有走位空档。轻弹会在回程的水带里折向侧面。", "The gap between currents gives room to move. The return sends one light shot sideways."],
	"adventure_hoenn_ghost_stitch": ["紫色影线从松到紧。斩击穿过线时，两端向外弹开。", "The violet thread tightens. A slash through it makes the two ends snap apart."],
	"adventure_hoenn_dune_crosswind": ["贴地沙纹显示风向。轻弹折弯，重弹保持原来的路径。", "Ground-level sand shows the wind direction. Light shots bend and heavy shots stay on course."],
	"hoenn_magnetic_grip": ["拉住突进时，蓝色磁弧和折线会标出对手的新方向。", "A blue magnetic arc and bent trail show the dash's new direction."],
	"hoenn_iron_pivot": ["合颚后有救援窗口。队友打断时，颚齿会张开并释放目标。", "The closed jaws show the rescue window. A teammate's hit opens them and frees the target."],
	"canon_bug_buzz@butterfree": ["每段落点先亮起，再展开一对银白翼弧；翼弧外侧保留走位空间。", "Each impact marker lights before a pair of silver wing arcs opens."],
	"canon_stone_edge@golem": ["沿预警线看真正向前滚动的岩球，岩球边缘和拖出的尘带清楚区分。", "The rotating boulder marks the moving collision front. Dust trails behind it."],
	"canon_brave_bird@farfetchd": ["青色刀锋随大葱鸭前进，切到目标时只在碰撞点亮一下。", "A green cutting edge travels with the dive and flashes at contact."],
	"canon_inferno@rapidash": ["每一拍都在战线上留下成对火蹄，最后一个落点最远。", "Each beat stamps two flames along the lane. The final pair lands farthest away."],
	"canon_fire_blast@magmar": ["每一拍都在落点烧出一个「大」字，外围亮圈给出那一拍的伤害范围。", "Each burst writes 大 in flame at the target point. Its outer ring marks that pulse's hit area."],
	"canon_headbutt@kangaskhan": ["袋兽用头连顶两次，先短顶，再抬头撞出更重的一击。", "Kangaskhan leads with a short headbutt and follows with a heavier head-first strike."],
	"johto_steelix_iron_tail": ["尾尖带动一节节钢甲甩过身前，可扫开覆盖范围内的轻弹。", "Linked steel segments swing across the front and cut light shots in reach."],
	"adventure_pincer_clamp": ["双钳先张开，夹中时两侧的齿扣拢，再向前摔。", "Both pincers open, lock around a caught target, and then throw it forward."],
	"adventure_feather_barricade": ["三枚钢羽并排推进，排成一面能与轻弹对撞的羽墙。", "Three parallel steel feathers form a moving wall that can clash with light shots."],
	"canon_close_combat@pinsir": ["留意目标从地面被抬起，到重新落地时才出现重击。", "Watch the target lift off the ground. The heavy hit lands with the drop."],
	"canon_stone_edge@kabutops": ["白色浪尖向外推开，靠浪尖的位置才是移动中的命中区。", "The pale foam moves outward with the active hit region."],
	"curated_blizzard@articuno": ["四轮冰晶从固定落点周围掠过。地上的亮边标出下一轮的范围。", "Four flurries sweep around a fixed point. The bright edge marks the next hit area."],
	"canon_thunder@zapdos": ["沿地面三个逐次点亮的标记看落雷，可以横向走出雷线。", "Three ground markers show the lightning path. Sidestep to leave the lane."],
	"canon_heat_wave@moltres": ["亮橙色火浪前沿朝外扩张，火线经过后地面恢复平静。", "The orange heat front expands outward, leaving open ground behind it."],
	"johto_sneasel_triple_axel@sneasel": ["冰痕连起三个落脚点，左右交替二斩后接一道重切。", "Ice trails connect three footfalls with alternating cuts and a heavy finish."],
	"johto_heracross_megahorn@heracross": ["长角形的亮边随冲锋前移，完整冲锋只有一条直线。", "A horn-shaped edge marks the moving front of the straight charge."],
	"johto_ursaring_thrash@ursaring": ["左右爪依次落下，第三拍两爪同时砸地。", "The paws land in alternation before the final double slam."],
	"johto_raikou_thunder@raikou": ["地面雷圈逐次缩紧，最后一拍聚在中央。", "The lightning circle narrows toward its center, where the final bolt lands."],
	"johto_entei_sacred_fire@entei": ["地裂从炎帝身前向远处推进，三根火柱从裂口依次升起。", "Ground fissures advance down the lane, each followed by a rising fire pillar."],
	"adventure_frost_feather": ["三枚冰羽从周身不同位置散开，凭弯曲的尾迹可以看出它们何时转向。", "Three frost feathers spread from different points. Each curved trail shows when it turns."],
	"adventure_leek_riposte": ["大葱在弹道前划出短弧，成功反弹时回弹会换上防守方的颜色。", "A short leek arc catches incoming shots. Reflected shots take on the defender's color."],
	"adventure_den_brace": ["受击处短促闪亮。架势期间承受一击后，下一次臂锤会追加爪击。", "The ward flashes at the point of contact. Taking a hit while braced adds a claw swipe to the next Hammer Arm."],
	"canon_razor_shell@kabutops": ["镰刀扫出水刃，可将挥砍区域内的来弹打回去。", "The shell blade sweeps a wide arc and can send incoming shots back."],
	"adventure_magma_stamp": ["喷发后原地留下细裂纹和余火，离开亮区可避开后续灼击。", "Glowing cracks remain after the eruption. Move out of them to avoid the remaining ticks."],
	"adventure_snowblind_step": ["弹道掠过原站位，狃拉从侧面还以一轮冰砾。", "The shot passes through the old position as Sneasel returns fire with Ice Shard."],

	"canon_future_sight@mew": ["念力残影逐步聚拢，最后都落在同一个标记。", "Psychic afterimages converge on the same marked spot."],
	"canon_future_sight@mewtwo": ["念力向标记中心压紧，短暂停顿后集中爆发。", "Psychic energy compresses at the marked center before a sharp impact."],
	"johto_meganium_synthesis@meganium": ["阳光覆盖的范围每隔一拍亮一下，同时治疗友方并伤害敌方。", "Sunlight pulses in the marked area, healing allies and damaging enemies with each pulse."],
	"johto_celebi_trick_room@celebi": ["分针每推进一格，时钟环闪一次，对环内敌人结算伤害。", "Each step of the hand flashes the dial and damages enemies inside."],
	"adventure_ferry_wake": ["水墙掠过对手后继续前进，撞到场边时分出的两道小浪各自判定。", "The wave rolls through enemies, then splits into two independent waves at the wall."],
	"johto_misdreavus_hex": ["先看两道幽火，再看恐惧印记出现后射出的四道幽火。", "Watch two wisps fire first, then four after the target is marked."],
	"johto_celebi_trick_room": ["地上的区域边界固定，单位进出边缘时会改变出手节拍。", "The field stays in place. Crossing its boundary changes a unit's attack cadence."],
	"adventure_alternating_jabs": ["左右交替出拳，四次拳迹各对一段命中，最后一拳的冲击稍重。", "Four alternating punch trails mark the individual hits, with a heavier last impact."],
	"canon_megahorn@nidoking": ["紫色螺旋在尖角前旋转，随尼多王一起突进；顶中后对手会被推开。", "A violet drill spins ahead of Nidoking's horn. The charge shoves its target on contact."],
	"adventure_rolling_boulder": ["五块石头从前方散成扇面，近身可能吃到多块。", "Five rocks spread in a fan. Close targets can be struck by several."],
	"johto_chikorita_reflect": ["身前出现半透明反射壁。拦住弹道时亮一下，回弹尾迹变成防守方的颜色。", "A translucent wall flashes on contact. The reflected trail takes on the defender's color."],
	"adventure_tandem_strike": ["幼崽先沿侧面打轻拳，随后袋兽本体补一记更重的直拳。", "The joey leads with a lighter strike from the side. Kangaskhan follows with a heavier straight punch."],
	"johto_tyranitar_sand_tomb": ["低矮沙圈贴着班基拉斯移动，敌人走出沙圈就脱离后续伤害。", "The low sand ring moves with Tyranitar. Enemies take no further ticks once they leave it."],
	"curated_lapras_ice_beam": ["一束窄冰光短闪，和长时间扫射的大招很好区分。", "A narrow flash of ice distinguishes this short beam from Lapras's sustained ultimate."],
	"canon_ice_beam@lapras": ["宽冰束以有限速度扫射，地上的浅霜提示已经扫过的位置。", "The wider ice beam sweeps at a limited turn rate, leaving a pale frost trail behind."],
}


const BEAM_LAYOUTS := {
	"twin": ["两束并排扫过，走位时要留意两条光路。", "Two parallel beams sweep side by side."],
	"fan": ["三束分向展开，分别覆盖中路和两翼。", "Three rays spread outward, covering the center and both flanks."],
	"segmented": ["同一方向分成三段，束段之间留有空隙。", "Three separate segments leave gaps along the same line."],
	"bounce": ["束线碰到场边会折向另一边，回折段也能命中。", "The beam changes direction at the wall and can hit along the reflected segment."],
}


static func signature_effect(config, family: String, stage: int) -> Dictionary:
	var sim := Sim.new(config, 1, {}, {"mode": "1v1", "seats": [
		{"side": "player", "roster": [family], "start_stage": stage},
		{"side": "opponent", "roster": ["lapras"]},
	]})
	var caster = sim.get_active_unit("player")
	var target = sim.get_active_unit("opponent")
	caster.state = "idle"
	target.state = "idle"
	target.position = caster.position + Vector2(48.0, 0.0)
	var tele := sim.start_signature(caster, caster.signature_move_id, target.position)
	Ultimate.activate(sim, caster, tele)
	return sim.ultimate_effects[0] if not sim.ultimate_effects.is_empty() else {}


static func build(config, unit, move_id: String, move: Dictionary, profile: Dictionary, effect: Dictionary, english: bool) -> Dictionary:
	Loc.set_locale("en" if english else "zh_CN")
	var damage: Array = []
	var visuals: Array = []
	var kind := String(profile.get("kind", move.get("kind", "")))
	var signature: bool = move_id == unit.signature_move_id
	var power := float(move.get("power", 0.0))
	var element := String(move.get("type", "normal"))
	var power_text := _number(power) if power > 0.0 else ("No direct damage" if english else "无直接伤害")
	_fact(damage, english, "属性", "Type", Loc.t("type." + element))
	_fact(damage, english, "基础威力", "Base power", power_text)
	if not signature and power > 0.0 and move.get("kind") in ["melee", "projectile", "dash", "volley"]:
		var multiplier: float = config.get_float("combat", "basic_attack_damage_mult", 1.0)
		_fact(damage, english, "普通招式倍率", "Regular move multiplier", _percent(multiplier))
	if signature:
		_signature_facts(damage, move, effect, power, english)
	else:
		_regular_facts(damage, config, move, profile, kind, english)
	_add_status(damage, config, move, profile, english)
	if profile.has("reflect_window"):
		_fact(damage, english, "晶面持续", "Crystal guard window", _seconds(float(profile["reflect_window"]), english))
		_fact(damage, english, "两次反弹间隔", "Time between reflections", _seconds(float(profile["reflect_interval"]), english))
	if profile.get("harmony", false):
		_fact(damage, english, "打断条件", "Interrupt condition", "第二、第三枚命中同一目标的常规前摇" if not english else "The second and third notes hit the same foe during a regular windup")
	if profile.has("return_deflect_deg"):
		_fact(damage, english, "回卷偏转", "Return deflection", "一发敌方轻弹" if not english else "One hostile light shot")
	if profile.has("reprisal_window"):
		_fact(damage, english, "反撞蓄力保留", "Stored counter window", _seconds(float(profile["reprisal_window"]), english))
	if profile.has("spore_duration"):
		_fact(damage, english, "孢团数量", "Spore pods", "5")
		_fact(damage, english, "留场时长", "Time on the ground", _seconds(float(profile["spore_duration"]), english))
		_fact(damage, english, "单颗倍率", "Damage scale per pod", _percent(float(profile["spore_scale"])))
	if profile.has("rect_width"):
		_fact(damage, english, "横扫宽度与纵深", "Sweep width × depth",
			"%s × %s" % [_number(float(profile["rect_width"])), _number(float(profile["rect_depth"]))])
	if move.has("wind_funnels"):
		_fact(damage, english, "龙卷风数量", "Tornado funnels", str(move["wind_funnels"]))
	if profile.has("ridge_seconds"):
		_fact(damage, english, "岩脊存留", "Ridge duration", _seconds(float(profile["ridge_seconds"]), english))
	if move.get("wave_barrel_cover", false):
		_fact(damage, english, "木桶掩护", "Barrel cover", "木桶后的窄带可挡下该次浪击" if not english else "A narrow strip behind a barrel avoids the wave")
	if move.get("compression", false):
		_fact(damage, english, "三段效果", "Three pulse effects", "推偏轻弹、拉近目标、集中重击" if not english else "Deflect light shots, pull targets in, then deal the strongest hit")
	if profile.has("tether_seconds"):
		_fact(damage, english, "刺击与回拉倍率", "Thrust and pull damage scales", _scales([Ultimate.TETHER_HIT_SCALE, 1.0 - Ultimate.TETHER_HIT_SCALE]))
		_fact(damage, english, "收线前等待", "Delay before the pull", _seconds(float(profile["tether_seconds"]), english))
	if profile.has("pull_seconds"):
		_fact(damage, english, "回拉持续", "Pull duration", _seconds(float(profile["pull_seconds"]), english))
	if profile.has("bend_dash_deg"):
		_fact(damage, english, "突进偏转角", "Dash deflection", _number(float(profile["bend_dash_deg"])) + "°")
	if move.has("crosswind_deg"):
		_fact(damage, english, "轻弹最大偏转", "Maximum light-shot deflection", _number(float(move["crosswind_deg"])) + "°")
	if move.get("ally_can_break_grab", false):
		_fact(damage, english, "队友救援窗口", "Teammate rescue window", _seconds(float(move["toss_duration"]), english))
	_add_followup(damage, config.section("adventure_followups").get(unit.form_id, {}), move_id, english)
	var cooldown: float = Config.signature_charge_seconds(config.card("signature"), config.section("combat"), unit.evolution_stage, unit.speed, move) if signature else config.move_cooldown_seconds(move, unit.speed)
	if cooldown > 0.0:
		_fact(damage, english, "大招充能" if signature else "招式冷却", "Ultimate charge" if signature else "Cooldown", _seconds(cooldown, english))
	var windup := float(move.get("windup", 0.0))
	if windup > 0.0:
		_fact(visuals, english, "出手前摇", "Windup", _seconds(windup, english))
	var delay := float(profile.get("delay", 0.0))
	if delay > 0.0:
		_fact(visuals, english, "预警后的额外延迟", "Delay after the cue", _seconds(delay, english))
	var geometry := String(move.get("ultimate_pattern", kind)) if signature else kind
	var cue: Array = SPECIAL_VISUALS.get(move_id + "@" + String(unit.form_id), SPECIAL_VISUALS.get(move_id, VISUALS.get(geometry, [])))
	if cue.is_empty():
		cue = _fallback_cue(move)
	_fact(visuals, english, "动图看点", "What to watch", String(cue[1 if english else 0]))
	var layout: Array = BEAM_LAYOUTS.get(move.get("beam_layout", ""), [])
	if not layout.is_empty():
		_fact(visuals, english, "光束形态", "Beam layout", layout[1 if english else 0])
	var beam_burst := float(move.get("beam_burst_seconds", 0.0))
	if beam_burst > 0.0:
		_fact(visuals, english, "每次亮束", "Each beam burst", _seconds(beam_burst, english))
	if bool(move.get("beam_guardable", false)) and geometry in ["laser", "channel"]:
		_fact(visuals, english, "可对波", "Beam clash", "Opposing beams can meet at the visible crossing." if english else "光束相遇时，交点会亮起并进入对波。")
	return {"damage": damage, "visuals": visuals, "show_formula_note": power > 0.0}


static func _regular_facts(rows: Array, config, move: Dictionary, profile: Dictionary, kind: String, english: bool) -> void:
	var scale := float(profile.get("scale", move.get("burst_damage_scale", 0.45) if kind == "burst" else 1.0))
	var count := int(profile.get("count", move.get("count", move.get("burst_count", 1))))
	var interval := float(profile.get("interval", 0.0))
	var spread := float(profile.get("spread", move.get("spread_deg", 0.0)))
	var grouped := kind in ["fan", "fox_fire"] or (kind in ["stagger", "volley"] and spread != 0.0) \
		or (kind == "projectile" and int(move.get("burst_count", 1)) > 1 and float(move.get("burst_step_deg", 12.0)) != 0.0)
	if profile.has("lob_spacing"):
		var first_hit := float(Sim.SCATTER_DAMAGE[0])
		_fact(rows, english, "落点数量", "Impact areas", "3")
		_fact(rows, english, "单独命中中间或两翼", "Center or side hit on its own",
			_scales([scale * first_hit, float(profile["lob_side_scale"]) * first_hit]))
		_fact(rows, english, "同目标多重命中修正", "Same-target hit adjustment", _scales(Sim.SCATTER_DAMAGE.slice(0, 3)))
	elif grouped and count > 1:
		var ranged_scale := float(move.get("burst_damage_scale", 0.45)) if kind == "projectile" else scale
		var values: Array = []
		for i in count:
			values.append(ranged_scale * float(Sim.SCATTER_DAMAGE[mini(i, Sim.SCATTER_DAMAGE.size() - 1)]))
		_fact(rows, english, "弹道数量", "Projectiles", str(count))
		_fact(rows, english, "同轮命中同一目标", "Successive hits on one target", _scales(values))
	elif kind == "fork":
		_fact(rows, english, "两翼单发倍率", "Each side shot", _percent(scale * float(profile.get("split_scale", 1.0))))
		if profile.has("split_center_scale"):
			_fact(rows, english, "分裂后中路倍率", "Center shot after the split", _percent(scale * float(profile["split_center_scale"])))
		_fact(rows, english, "同目标连中修正", "Same-target hit adjustment", _scales(Sim.SCATTER_DAMAGE.slice(0, 3)))
	elif kind == "return" and profile.get("retrace", false):
		_fact(rows, english, "去程与回程倍率", "Outward and return scales", _scales([scale, float(profile["return_scale"])]))
	elif kind in ["combo", "ribbon"]:
		var values: Array = []
		values.resize(count - 1 if kind == "combo" else 1)
		values.fill(scale)
		values.append(float(profile.get("finisher_scale", scale)))
		_fact(rows, english, "逐段倍率", "Hit scales in order", _scales(values))
	elif scale != 1.0 and float(move.get("power", 0.0)) > 0.0:
		_fact(rows, english, "单段倍率", "Per-hit scale", _percent(scale))
	var field: Dictionary = Ultimate.DAMAGE_FIELDS.get(profile.get("field", ""), {})
	if not field.is_empty():
		_fact(rows, english, "持续伤害", "Periodic damage", _percent(float(field["scale"])))
		_fact(rows, english, "伤害间隔", "Damage interval", _seconds(float(field["interval"]), english))
	if interval > 0.0:
		_fact(rows, english, "间隔", "Interval", _seconds(interval, english))
	if profile.has("marked_count"):
		_fact(rows, english, "带印记时弹道数", "Projectiles against marked enemies", str(profile["marked_count"]))
		var marked_scales: Array = []
		for i in int(profile["marked_count"]):
			marked_scales.append(scale * float(Sim.SCATTER_DAMAGE[mini(i, Sim.SCATTER_DAMAGE.size() - 1)]))
		_fact(rows, english, "带印记时连续命中同一目标", "Successive hits against the same marked enemy", _scales(marked_scales))
	if profile.get("wall_split", false):
		_fact(rows, english, "碰墙分出", "On wall impact", "两道折返水浪" if not english else "Two returning waves")
		_fact(rows, english, "每道折返水浪倍率", "Damage scale per returning wave", _percent(float(profile["wall_split_scale"])))
		_fact(rows, english, "折返最远距离", "Return travel distance", _number(float(profile["wall_split_travel"])))
	if move.has("hit_defense_stages"):
		_fact(rows, english, "每次命中自身防御阶段", "Own Defense stages per damaging hit", "+%d · %s" % [int(move["hit_defense_stages"]), _seconds(float(move["hit_defense_duration"]), english)])
	if move.has("steal_defense_duration"):
		_fact(rows, english, "命中吸取防御", "Defense stolen on a damaging hit",
			("1 stage · " if english else "一阶 · ") + _seconds(float(move["steal_defense_duration"]), english))
	var duration := float(profile.get("field_duration", profile.get("duration", 0.0)))
	if kind == "rebound_combo":
		_fact(rows, english, "随机连击", "Random combo length", "3–5 hits" if english else "3～5 击")
	elif duration > 0.0:
		_fact(rows, english, "效果持续", "Effect duration", _seconds(duration, english))
		if kind in Ultimate.REGULAR_EFFECTS and interval > 0.0:
			var checks := floori((duration + 0.000001) / interval) + (1 if kind == "copy_echo" else 0)
			_fact(rows, english, "判定次数", "Hit checks", str(checks))
	if move.get("kind") == "heal" and float(move.get("heal_pct", 0.0)) > 0.0:
		_fact(rows, english, "回复目标最大生命", "Target max HP restored", _percent(float(move["heal_pct"])))
	if kind == "ward":
		_fact(rows, english, "护盾减伤", "Ward damage reduction", _percent(float(profile["reduction"])))
	var clear := int(profile.get("clear", 0))
	if clear > 0:
		var reflect := float(profile.get("reflect", 0.0))
		_fact(rows, english, "弹幕反制", "Projectile counter",
			("Up to %d light shots · reflected damage %s" % [clear, _percent(reflect)] if english else "最多处理 %d 发轻弹，反弹伤害倍率 %s" % [clear, _percent(reflect)])
			if reflect > 0.0 else ("Cuts up to %d light shots" if english else "最多劈开 %d 发轻弹") % clear)
	if move.get("status") == "mirror_wall":
		_fact(rows, english, "同一弹道的反弹上限", "Reflection limit per shot", str(Sim.MAX_REFLECTIONS))


static func _signature_facts(rows: Array, move: Dictionary, effect: Dictionary, power: float, english: bool) -> void:
	var recovery := int(move.get("heal_pulse_count", 0)) > 0
	var launch_hits: bool = not recovery and move.get("ultimate_target", "") not in ["self_buff", "time_room"]
	var initial := Ultimate.base_damage_scale(move) if launch_hits else 0.0
	if power > 0.0 and initial > 0.0:
		_fact(rows, english, "释放时伤害倍率", "Release damage scale", _percent(initial))
	if effect.is_empty():
		if move.get("ultimate_pattern") == "cannon":
			_fact(rows, english, "重弹命中倍率", "Projectile hit scale", _percent(1.0))
		if move.get("ultimate_target") == "time_room":
			var duration := clampf(float(move.get("field_duration", 5.0)), 1.0, 7.0)
			_fact(rows, english, "场地持续", "Field duration", _seconds(duration, english))
			var shift := float(move.get("field_cooldown_shift", 0.0))
			if shift > 0.0:
				_fact(rows, english, "友方冷却", "Allied cooldown duration", _percent(1.0 - shift))
				_fact(rows, english, "敌方冷却", "Enemy cooldown duration", _percent(1.0 + shift))
			var tick := float(move.get("field_tick_interval", 0.0))
			if tick > 0.0:
				_fact(rows, english, "每格伤害间隔", "Damage interval per clock step", _seconds(tick, english))
				_fact(rows, english, "总判定次数", "Total hit checks", str(ceili(duration / tick) - 1))
		return
	var duration := float(effect["duration"])
	var interval := float(effect["interval"])
	var first := float(effect["next_pulse"])
	_fact(rows, english, "释放后持续", "Duration after release", _seconds(duration, english))
	if move.has("flight_seconds"):
		_fact(rows, english, "飞行移速", "Flight speed", _percent(float(move["flight_speed"])))
		_fact(rows, english, "光波间隔", "Time between eye rays", _seconds(interval, english))
		_fact(rows, english, "单次光波倍率", "Damage scale per ray", _percent(float(move["flight_pulse_scale"])))
		return
	if effect.has("wave_front") or effect.has("charge_front"):
		_fact(rows, english, "经过目标时", "On passing through the target", _percent(1.0))
		return
	if float(move.get("rapid_attack_seconds", 0.0)) > 0.0:
		_fact(rows, english, "变身期间", "While transformed",
			"Half-length windups, attack cooldowns recover twice as fast." if english else "招式前摇减半，攻击冷却以两倍速度恢复。")
		return
	var beats := maxi(0, floori((duration - first + 0.000001) / interval) + 1)
	if beats == 0:
		return
	var pattern := String(effect["pattern"])
	var periodic := clampf(float(move.get("pulse_damage_scale", 0.0)), 0.0, 1.0) if recovery else 0.0
	if power > 0.0 and pattern != "counter":
		var phases: Array = []
		for beat in beats:
			if pattern == "toss":
				phases.append(1.0)
			elif pattern == "orbit":
				phases.append(0.24)
			elif not recovery or periodic > 0.0:
				phases.append(Ultimate.pulse_damage_scale(move, effect, beat, periodic))
		if not phases.is_empty():
			_fact(rows, english, "后续各段倍率" if initial > 0.0 else "各段倍率",
				"Follow-up scales" if initial > 0.0 else "Hit scales in order", _scales(phases))
	elif pattern == "counter":
		_fact(rows, english, "反击条件", "Counter condition",
			"The ward must absorb damage. More stored damage raises the counter's power." if english else "护盾吸收伤害后才会反击，吸收越多，反击越重。")
	if recovery:
		_fact(rows, english, "每段回复最大生命", "Max HP restored per pulse", _percent(clampf(float(move.get("pulse_heal_pct", 0.0)), 0.0, 0.05)))
	if move.has("pulse_radius_growth"):
		var radii := PackedStringArray()
		for i in beats:
			radii.append(_number(Ultimate.delayed_pulse_radius(move, float(effect["radius"]), i)))
		_fact(rows, english, "各段判定半径", "Hit radii in order", " / ".join(radii))
	if bool(move.get("lane_strikes", false)):
		_fact(rows, english, "落点数量", "Impact points", str(beats))
	elif beats > 1:
		_fact(rows, english, "后续判定次数" if initial > 0.0 else "判定次数", "Follow-up checks" if initial > 0.0 else "Timed checks", str(beats))
	if beats > 1:
		_fact(rows, english, "每段间隔", "Time between checks", _seconds(interval, english))
	if not is_equal_approx(first, interval) or beats == 1:
		_fact(rows, english, "释放后首段", "First check after release", _seconds(first, english))


static func _add_status(rows: Array, config, move: Dictionary, profile: Dictionary, english: bool) -> void:
	var status := String(move.get("status", ""))
	if status.is_empty():
		return
	var definition: Dictionary = config.status_def(status)
	var status_text := Loc.status_name(status) if Loc.has_key("status." + status) else ""
	if status_text.is_empty():
		return
	var duration := float(move.get("duration", 0.0))
	if duration <= 0.0:
		duration = float(definition.get("duration", 0.0))
	var chance := float(move.get("status_chance", 1.0))
	if duration > 0.0 and not is_equal_approx(duration, float(profile.get("duration", -1.0))):
		status_text += " · " + _seconds(duration, english)
	if chance < 1.0:
		status_text += " · " + _percent(chance)
	_fact(rows, english, "附带状态", "Applied status", status_text)


static func _add_followup(rows: Array, tuning: Dictionary, move_id: String, english: bool) -> void:
	if tuning.is_empty():
		return
	var style := String(tuning["style"])
	if move_id == tuning.get("guard_source", ""):
		_fact(rows, english, "挡下近身攻击后的反击", "Counter after a close block", Loc.move_name(String(tuning["move"])))
		_fact(rows, english, "反击倍率", "Counter damage scale", _percent(float(tuning["scale"])))
		_fact(rows, english, "可触发次数", "Available triggers", str(int(tuning["charges"])))
	elif move_id == tuning["source"]:
		_fact(rows, english, "强化窗口", "Empowerment window", _seconds(float(tuning["seconds"]), english))
		_fact(rows, english, "可触发次数", "Available triggers", str(int(tuning["charges"])))
	elif move_id == tuning["move"]:
		_fact(rows, english, "强化来源", "Empowered by", Loc.move_name(String(tuning["source"])))
		if tuning.has("scale") and style not in ["grip_throw", "pouch_reply", "water_flank"]:
			_fact(rows, english, "强化追加段倍率", "Empowered follow-up scale", _percent(float(tuning["scale"])))


static func _fallback_cue(move: Dictionary) -> Array:
	var kind := String(move.get("kind", ""))
	if move.has("evade_distance"):
		return ["出手后突然改变位置，留意原先站位和落点。", "The caster changes position. Watch the point they leave and where they land."]
	if kind in ["status", "guard", "protect", "field"]:
		return ["施放时留意状态变化和生效范围。", "Watch for the status change and the area it affects."]
	if kind == "heal":
		return VISUALS["healing"]
	if kind in ["projectile", "volley"]:
		return VISUALS["dart"]
	return ["留意施法方向和命中瞬间的反馈。", "Watch the direction of the attack and the feedback on impact."]


static func _fact(rows: Array, english: bool, zh: String, en: String, value: String) -> void:
	rows.append([en if english else zh, value])


static func _number(value: float) -> String:
	return String.num(value, 2).trim_suffix(".0")


static func _seconds(value: float, english: bool) -> String:
	return _number(value) + (" s" if english else " 秒")


static func _percent(value: float) -> String:
	return _number(value * 100.0) + "%"


static func _scales(values: Array) -> String:
	var formatted := PackedStringArray()
	for value in values:
		formatted.append(_percent(float(value)))
	return " / ".join(formatted)
