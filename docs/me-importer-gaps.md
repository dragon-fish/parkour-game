# ME 关卡导入：漏掉与简化的地方

数字是原版 sp01a–sp09（Kismet 另含序章）里的数量，由原始包清点得出。Kismet 节点只计真的有连线触发的。

## 没有处理，会改变关卡行为

| 原版内容 | 数量 | 现在的结果 |
|---|---|---|
| `SeqAct_AttachToActor` | 97 | 运行时挂到电梯、列车等物体上的东西不会跟着动 |
| `SeqEvent_LOS` | 94 | “玩家看到某处”才触发的事件从不发生 |
| `SeqEvent_RigidBodyCollision` | 73 | 撞上散落物触发的事件从不发生 |
| `SeqAct_SetPhysics`、`SeqAct_SetBlockRigidBody` | 24、20 | 脚本让它掉落或失去阻挡的物体不变，sp05 占 36 个 |
| `SeqEvent_Destroyed`、`SeqEvent_Mover` | 37、8 | 事件从不发生 |

## 没有处理，只影响观感

| 原版内容 | 数量 | 现在的结果 |
|---|---|---|
| `DecalActor` | 4016 | 贴花（污渍、标线、涂鸦）全部没有 |
| `SeqAct_SetMaterial`、`SeqAct_SetMatInstScalarParam` | 295、125 | 脚本切换的灯牌、屏幕、信号灯不变 |
| 过场的 `InterpTrackToggle`、`InterpTrackFloatProp`、`InterpTrackSound` | 172、139、103 | 过场里的粒子开关、灯光明暗变化、声音没有 |
| `SeqAct_TdFadeEffect`、`SeqAct_TdCameraShake` | 130、28 | 没有黑场过渡和镜头震动 |

## 有意不做

- 敌人与战斗：工厂节点不生成任何人，等它们被打倒的地方直接当作战斗已结束，追逐战因此整段略过。
- `SeqAct_StreamingZone`：没有任何连线触发它，是制作时的记录。
- 环境音 `AmbientSound`、寻路节点、掩体。

## 近似处理

- 材质只能烘焙一套 UV；同一材质的贴图用不同 UV 时，其余贴图取平均。
- 反射贴图（cube map）只取平均色，靠反射成形的外墙（sp09 大厦）因此是纯色。
- 会动的贴图只做了流水、水花和飞机尾流（形状固定，水纹在上面流）；实心材质上的转动和切换（风扇、广告屏、墙上的水光）仍是静止的。
- 灯不投影，光会穿墙；`TdAreaLight` 按点光源或聚光灯处理。
- 使用键的多段反馈（阀门的开始、转动、完成）在站够时间后一次全部触发。
- 布料骨骼网格中的旗帜、围网等没有导出。

## 找不到原因的单点问题

- sp05 `(-418.6, -0.4, 159.9)` 门外只有远景；`(86.5, -2.9, 125.5)` 的电梯。
- 部分 `BlockingVolume` 的碰撞外形生成失败，墙不存在。
- 船舱里的纸箱闪烁；`S_Crate_01` 有 4 对重合的三角面。
