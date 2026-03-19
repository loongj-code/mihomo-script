# Mihomo Windows 通用配置与管理脚本

这套仓库面向 Windows + PowerShell 场景，目标是把 `mihomo` 的常见使用方式收敛成一套低心智负担的本地工具：

- 菜单式管理脚本
- 支持订阅和个人自建节点
- 默认集成 `MetaCubeXD` Web 面板
- 预置常见策略组、规则集与基础防泄露配置
- 默认控制面板密码为 `123456`

## 目录结构

```text
config/                  生成后的主配置
profiles/                订阅与本地设置输入
profiles/providers/      自建节点 YAML 文件
scripts/                 管理脚本
ui/                      Web 面板目录
data/                    运行时缓存、日志、PID、运行态记录
```

## 快速开始

1. 从 Mihomo 发布页下载 Windows 可执行文件，并放到仓库根目录，文件名保持为 `mihomo-windows-amd64.exe`
2. 运行 `scripts\manage.cmd`
3. 首次使用时，到“高级维护”里执行“初始化工作区”
4. 首次使用时，到“高级维护”里执行“安装 / 更新 Web 面板”
5. 到“节点管理”里维护订阅和自建节点
6. 平时直接用主菜单的“启动 Mihomo”
7. 需要全局接管时，再到“高级维护”里用“临时 TUN 模式启动”

## 主菜单

```text
1. 启动 Mihomo
2. 停止 Mihomo
3. 重启 Mihomo
4. 打开 Web 面板
5. 查看状态
6. 切换默认启动模式
7. 节点管理
8. 高级维护
H. 帮助
```

- 主菜单只保留日常高频操作。
- `H` 会显示脚本内帮助，不需要退出去翻 README。

## 子菜单说明

### 节点管理

- 管理订阅：查看、新增、启停、删除订阅，修改拉取代理，立即刷新订阅，或直接打开 `settings.json`
- 管理自建节点：编辑 `profiles/providers/personal.nodes.yaml`，或追加 YAML 节点片段

### 高级维护

- 临时代理模式启动：只覆盖本次启动，不改默认模式
- 临时 TUN 模式启动：只覆盖本次启动，不改默认模式
- 切换 Windows 系统代理：应急手工开关
- 检测配置：重新生成后做 `mihomo` 语法检测
- 安装 / 更新 Web 面板：下载 `MetaCubeXD`
- 初始化工作区：首次使用时执行一次即可

## 启动模式

### 代理模式

- 默认模式是 `proxy`
- 启动成功后，脚本会自动联动 Windows 系统代理到 `mixed-port`
- 停止时，脚本会回收自己接管的系统代理状态

### TUN 模式

- 适合需要更完整系统流量接管的场景
- 需要管理员权限运行 PowerShell
- 启动前脚本会直接检查权限，不满足就拦截

## 配置文件

### `profiles/settings.json`

关键字段：

- `app.secret`
  控制面板密码，默认 `123456`
- `app.mixedPort`
  混合端口，当前默认 `7890`
- `app.startMode`
  默认启动模式，值为 `proxy` 或 `tun`
- `app.systemProxyAuto`
  代理模式下是否自动联动 Windows 系统代理
- `app.subscriptionProxy`
  订阅默认拉取代理，默认是 `DIRECT`，也可以填 `自建节点` 或具体节点名
- `subscriptions`
  订阅列表，支持多个订阅

如果你只想把模板提交到仓库、真实配置只留本地，可以使用：

- `profiles/settings.local.json`
  本地私有设置，脚本会优先读取它
- `profiles/providers/personal.nodes.local.yaml`
  本地私有自建节点，脚本会优先读取它

### `profiles/providers/personal.nodes.yaml`

这里只放 `proxies:` 节点列表，不要放 `proxy-groups` 和 `rules`。

示例：

```yaml
proxies:
  - name: "loong-hy2"
    type: hysteria2
    server: 47.236.127.81
    port: 9322
    password: "loong"
    sni: bing.com
    skip-cert-verify: true
```

## 命令行用法

常用动作：

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action Help
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action Start
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action StartTun
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action RefreshProviders
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action Stop
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts\mihomo-manager.ps1 -Action Status
```

## 常见使用流

### 日常使用

1. 启动 Mihomo
2. 打开 Web 面板
3. 在面板里切换策略组或节点
4. 不用时停止 Mihomo

### 改了订阅或自建节点之后

1. 修改节点
2. 直接重启 Mihomo，脚本会自动重新生成并检测配置

### 订阅直连拉不下来时

1. 进入“节点管理 -> 管理订阅”
2. 先把“默认拉取代理”改成 `自建节点`，或把某个订阅的拉取代理单独改成具体自建节点名
3. 如果 Mihomo 正在运行，直接执行“立即刷新订阅”
4. 如果 Mihomo 没在运行，就先启动或重启后再刷新

### 订阅坏了但自建节点可用

1. 保留订阅也可以
2. 在面板里把 `默认代理`、`AIGC`、`Google` 等策略切到自建节点组

## 故障排查

- UI 里订阅 `http = 0`
  说明订阅 provider 没拉到节点，不代表自建节点坏了
- 订阅更新失败但自建节点可用
  先把订阅拉取代理从 `DIRECT` 改成 `自建节点` 或具体自建节点，再执行“立即刷新订阅”
- 节点“测速不可用”但实际能上网
  多半是 `url-test` 目标不适合当前线路，不等于节点彻底不可用
- TUN 启动被拒绝
  先用管理员权限打开 PowerShell，再执行脚本
- Windows 系统代理状态不对
  先看“查看状态”，再到“高级维护”里手工切换系统代理

## 说明

- 当前仓库默认只提交模板，不提交你的真实订阅与真实节点
- “生成配置”不再单独放在主菜单，启动和检测前会自动处理
- Web 面板目录默认是 `ui/metacubexd`
