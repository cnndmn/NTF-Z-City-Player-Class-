# MTF NU-7 · Hammer Down（铁锤落下）

一个 [Z-City](https://steamcommunity.com/sharedfiles/filedetails/?id=3657285193) 的阵营扩展：加入 **MTF Nu-7** 的三个兵种，带分层防弹护甲、夜视仪、专属语音与体质系统。

> 本仓库**不含任何模型 / 材质 / 音效资源**。模型来自外部创意工坊，仅以路径引用。

---

## 特性

### 兵种（各自一个独立文件，互不影响）

| 注册键 | 显示名 | 模型 | 主 / 副武器 | 躯干 / 头部护甲 | 钝伤 / 冲击保留 |
|---|---|---|---|---|---|
| `MTFNU7Soldier` | MTF NU7 HD Soldier | Nu-7 Autorifleman | M4A1 / Glock 26 | 13.9 / 11 | 0.70 / 0.70 |
| `MTFNU7MachineGunner` | MTF NU7 HD Machine Gunner | Nu-7 Exo | M249 / Glock 26 | 14.4 / 13.6 | 0.60 / 0.60 |
| `MTFNU7Commander` | MTF NU7 HD Commander | Nu-7 Officer | Desert Eagle / — | 13.9 / **无甲** | 0.70 / 0.70 |

### 系统

- **分层防弹**：按骨骼分区挂甲板（头 / 颈 / 胸 / 腹 / 骨盆 / 大臂），每块独立防护值；被挡下的子弹先转为钝器伤害再削减，不产生枪伤 / 流血贴图
- **尸体护甲**：布娃娃按自身 `armors` 启用护甲盒，修复本体死亡后 `armors` 被清空导致“未击穿也有伤口”的问题
- **钝伤吸收**：伤害链最前置结算（`PreHomigradDamage`），只在该发子弹命中实际甲板范围时生效；腿 / 手 / 前臂 / 无头甲职业的头部不吃减伤
- **冲击力削减**：未击穿时按兵种 `impact` 值削减 `DamageForce`（与钝伤同值）
- **夜视仪**：Z-City 新装备系统 EYES 槽 + 轮盘开关 + 出生自动关闭 + 爆头移除（随头部消失）
- **语音**：自定义轮盘保留 10 条 Nu-7 语音；ZC 原版自动短语对兵种禁用，`pain > 60` 时落锤痛苦声会随轮盘项手动触发，也会通过 `Org Think` 自动喊出（12–20 秒冷却，不进轮盘库）
- **内心独白**：落锤兵种不显示 ZC 原生文字独白 / 状态碎碎念（`HG_CanThoughts` 返回 `false`，同本体 Combine / Gordon）
- **通信音效**：开麦开始 / 闭麦结束 / 打字发送播放 Nu-7 通信音（照联合军逻辑）
- **体质**：移速 / 出血 / 腿力 / 耐力 / 抗疼 / 后座 / 近战攻速 / 跳跃力，全部按兵种配置
- **面槽限制**：face 槽只允许防毒面具 `mask2`；指挥官额外白名单 `mask1` / `ent_new_armor_mask1`（Balistic Mask），其它面槽装备穿戴即拒绝
- **皮肤校验**：当前模型不是本包引用的 Nu-7 模型时整套机制不运行（清体质 / 卸护甲 / 卸夜视仪），换回模型自动恢复，控制台英文提示

---

## 依赖

### 必需

| 内容 | 工坊 |
|---|---|
| Z-City 本体 | [`3657285193`](https://steamcommunity.com/sharedfiles/filedetails/?id=3657285193) |
| Z-City Content | [`3657294321`](https://steamcommunity.com/sharedfiles/filedetails/?id=3657294321) |
| Nu-7 模型包（Autorifleman / Exo / Officer） | [`3671539653`](https://steamcommunity.com/sharedfiles/filedetails/?id=3671539653) |

---

## 安装

1. 订阅上表全部内容
2. 把本仓库放入 `garrysmod/addons/` 下的任意目录（或打包为 `.gma` 挂载）
3. 服务器与客户端都需要挂载 Z-City 本体与 Content

启动时控制台会打印各兵种护甲加载情况：

```
[MTFHD] 护甲已加载 MTFNU7Soldier：头部 11 / 其余 13.9，钝伤吸收 30%
[MTFHD] 护甲已加载 MTFNU7MachineGunner：头部 13.6 / 其余 14.4，钝伤吸收 40%
[MTFHD] 护甲已加载 MTFNU7Commander：头部 0 / 其余 13.9，钝伤吸收 30%
```

---

## 使用

| 指令 | 作用 |
|---|---|
| `mtfhd_class [玩家名/SteamID] [兵种键]` | 切换兵种（不填玩家 = 自己；填错兵种键会列出可用项） |
| `mtfhd_armor_debug 1` | 打印每次命中命中了哪块甲板、防护值与是否击穿 |
| `mtfhd_recoil` | 客户端打印本地 organism 的后座倍率 |

轮盘：

- `Night Vision: ON/OFF` —— 夜视仪开关（只在本兵种装备了 EYES 夜视仪时出现）
- `MTF Voice` —— 左键随机语音，右键展开具名列表

---

## 目录结构

```
lua/
├─ autorun/sh_mtfhd_loader.lua     挂载入口（自动收集 soldiers/*.lua）
└─ mtfhd/
    ├─ sh_mtfhd.lua                通用机制：注册职业 / 外观 / 体质 / 钩子 / 指令
    ├─ sh_mtfhd_armor.lua          护甲机制：注册护甲件 / 甲板 / 命中结算
    ├─ sh_mtfhd_gear.lua           夜视仪
    ├─ sh_mtfhd_voice.lua          语音轮盘
    └─ soldiers/                   ★ 兵种数据（每个兵种一个文件）
        ├─ sh_mtfhd_class_soldier.lua
        ├─ sh_mtfhd_class_machinegunner.lua
        └─ sh_mtfhd_class_commander.lua
```

---

## 加新兵种

复制 `lua/mtfhd/soldiers/sh_mtfhd_class_soldier.lua`，改文件名后修改：

1. `MTFHD.SOLDIERS["你自己的键名"]`：显示名 / 模型 / bodygroup / 武器 / 体质 / 护甲件 ID
2. `MTFHD.ARMOR_DEFS["你自己的键名"]`：防护值 / 钝伤吸收 / 甲板布局

加载器会自动收集 `soldiers/*.lua`，不需要改任何机制文件。

护甲甲板结构：

```lua
{ 护甲ID, 强度, 骨骼内偏移, 骨骼内角度, 半尺寸, 调试色, true, 该板防护值, 去重标签 }
```

可选字段 `protectedMul`：未击穿时再保留的伤害比例（对齐本体新护甲 `ProtectionDamageMul`，建议 0.60）。
可选字段 `penetratedMul`：击穿时再保留的伤害比例（对齐本体新护甲 `PenetratedDamageMul`，建议 0.80）。
可选字段 `blockedKeep`：未击穿时再保留的伤害比例（不写 = 只吃钝伤吸收）。
可选字段 `impact`：未击穿时冲击力保留倍率（不写回退 `blunt`，再没有则 0.4；通常与 `blunt` 同值）。

---

## 许可

本项目以 **GNU Affero General Public License v3.0** 发布，见 [LICENSE](LICENSE)。

本仓库为原创代码；引用的第三方内容（Z-City、模型包等）不随仓库分发，见 [NOTICE.md](NOTICE.md)。

第三方内容（Z-City、模型包等）**不随本仓库分发**，版权归各自作者所有。
