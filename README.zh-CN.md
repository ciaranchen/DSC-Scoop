# DSC-Scoop

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![DSC v3](https://img.shields.io/badge/DSC-v3.3%2B-purple)](https://github.com/PowerShell/DSC)
[![CI](https://github.com/ciaranchen/DSC-Scoop/actions/workflows/ci.yml/badge.svg)](https://github.com/ciaranchen/DSC-Scoop/actions/workflows/ci.yml)

[English](README.md)

DSC-Scoop 为 [DSC v3](https://github.com/PowerShell/DSC) 提供命令式资源，用声明式配置管理 Windows 上的 [Scoop](https://scoop.sh/) 软件包和软件源。

只需在 YAML 文件中描述你期望的 Scoop 状态，DSC 就能让系统自动收敛到目标状态——类似于 NixOS 的 `configuration.nix` 或 Ansible playbook 的体验。

## 功能

| 资源 | 能力 |
| --- | --- |
| `Scoop/Package` | 查看、安装、卸载、切换 Scoop 软件包版本。可追踪当前版本、用户/全局作用域、所属源和锁定状态。 |
| `Scoop/Bucket` | 查看、添加、删除 Scoop 软件源。可配置自定义 Git 仓库地址。 |
| `Scoop/Config` | 查看、设置和移除 Scoop 自定义配置项。 |

- 除 Scoop 本身外零外部依赖。
- DSC 原生支持，兼容所有 DSC v3 工具链。
- Schema 校验：DSC 在参数送达 Scoop 之前逐个属性校验类型与取值范围。

## 系统要求

- Windows，且运行 DSC 的账户已安装 [Scoop](https://scoop.sh/)。
- PowerShell 7+ (`pwsh`) 在 `PATH` 中可用。
- [DSC v3](https://github.com/PowerShell/DSC) (`dsc`) 在 `PATH` 中可用。

> **注意：** 全局安装 (`scope: global`) 需要额外的 Scoop global 安装，且可能需要管理员权限。资源脚本不会自行提权，始终以当前用户权限运行。

## 快速开始

### 1. 克隆并安装

```powershell
git clone https://github.com/ciaranchen/DSC-Scoop.git
cd DSC-Scoop
.\scripts\install.ps1
```

安装脚本会根据你的实际目录生成带正确路径的资源清单。

### 2. 配置 DSC 发现路径

将项目根目录加入 `DSC_RESOURCE_PATH`：

```powershell
# 仅当前会话:
$env:DSC_RESOURCE_PATH = "$PWD;$env:DSC_RESOURCE_PATH"

# 持久化（推荐）:
[Environment]::SetEnvironmentVariable('DSC_RESOURCE_PATH', $PWD, 'User')
```

> 设置持久化变量后需重启终端。

### 3. 验证

```powershell
dsc resource list 'Scoop/*'
```

预期输出：
```
Scoop/Bucket
Scoop/Package
```

### 4. 试用

```powershell
# 查看 Scoop 中的 Git 状态
dsc resource get --resource Scoop/Package --input '{"name":"git"}'

# 检查 Git 是否已安装
dsc resource test --resource Scoop/Package --input '{"name":"git","ensure":"present"}'

# 预览完整配置
dsc config test --file .\examples\scoop.yaml
```

## 配置示例

创建 `scoop.yaml`：

```yaml
$schema: https://raw.githubusercontent.com/PowerShell/DSC/main/schemas/v3/config/document.yaml
resources:
  - name: Git
    type: Scoop/Package
    properties:
      name: git
      ensure: present

  - name: Neovim
    type: Scoop/Package
    properties:
      name: neovim
      ensure: present

  - name: Main 源
    type: Scoop/Bucket
    properties:
      name: main
      ensure: present

  - name: Extras 源
    type: Scoop/Bucket
    properties:
      name: extras
      ensure: present

  - name: Aria2 集成
    type: Scoop/Config
    properties:
      name: aria2-enabled
      ensure: present
      value: "True"
```

然后：

```powershell
# 查看哪些地方偏离了目标状态
dsc config test --file .\scoop.yaml

# 应用配置，让系统收敛到目标状态
dsc config set --file .\scoop.yaml
```

更多示例见 [`examples/`](examples/) 目录。

## 资源参考

### `Scoop/Package`

| 属性      | 类型                  | 默认值    | 说明 |
| --------- | --------------------- | --------- | ---- |
| `name`    | string                | 必填      | Scoop 软件包名称。 |
| `ensure`  | `present` \| `absent` | `present` | 软件包是否应当存在。`absent` 会**彻底移除**所有已安装版本（purge）。 |
| `version` | string                | —         | 目标活跃版本。不存在则安装该版本，存在则切换到该版本。 |
| `scope`   | `user` \| `global`    | `user`    | 安装作用域。 |
| `bucket`  | string                | —         | 期望的来源 bucket（仅校验，不会自动添加 bucket）。 |
| `hold`    | boolean               | `false`   | 是否锁定软件包，禁止自动更新。 |

### `Scoop/Bucket`

| 属性       | 类型                  | 默认值    | 说明 |
| ---------- | --------------------- | --------- | ---- |
| `name`     | string                | 必填      | Bucket 名称。 |
| `ensure`   | `present` \| `absent` | `present` | Bucket 是否应当存在。 |
| `source`   | string (uri)          | —         | 添加 bucket 时使用的 Git 仓库地址。 |
| `branch`   | string                | —         | Git 分支；需配合 `source` 使用。 |
| `revision` | string                | —         | 预留字段，用于将来的 commit 锁定。 |

### `Scoop/Config`

| 属性     | 类型                  | 默认值    | 说明 |
| -------- | --------------------- | --------- | ---- |
| `name`   | string                | 必填      | Scoop 配置项名称。 |
| `ensure` | `present` \| `absent` | `present` | `present` 设置或校验值；`absent` 移除自定义值并恢复 Scoop 默认行为。 |
| `value`  | string                | —         | `ensure: present` 时必填，作为字符串处理。 |

## 工作原理

DSC-Scoop 是**命令式 DSC v3 资源**——本质上是纯 PowerShell 脚本，DSC 通过标准输入输出 JSON 协议与之通信：

1. DSC 读取资源清单（`.dsc.resource.json`）找到对应脚本路径。
2. DSC 将资源属性以 JSON 格式通过 stdin 传入。
3. 脚本查询或修改 Scoop 状态，然后将 JSON 写入 stdout。
4. DSC 对照内嵌 JSON Schema 校验输出结果。

不需要 DSC 模块，不需要第三方依赖——只有 PowerShell 和 Scoop。

## 当前局限

- **依赖 Scoop CLI：** 状态查询使用 `scoop export` 的 JSON 输出。行为基于当前 Scoop CLI 版本测试，老版本可能需要调整。
- **不会自动添加 bucket：** `bucket` 属性仅做状态校验，不会在安装前自动添加。请单独声明 Bucket 资源。
- **不支持 revision 锁定：** 暂不支持将 Bucket 固定在特定 commit，计划后续版本实现。
- **暂未覆盖 alias/cache：** 这些资源类型计划在后续阶段加入。
- **执行耗时：** 每次资源调用都会启动独立的 `pwsh` 和 `scoop` 进程，因此每次配置测试大约需要 5 秒（每个资源）。将相关资源合并到同一个配置文件中可以减少总轮次。
- **执行顺序：** DSC 不保证资源间的执行顺序。如果软件包依赖某个 bucket，请先单独声明 bucket 资源，或分多次执行 `dsc config set`。

## 开发

### 项目结构

```
DSC-Scoop/
├── manifests/               # 资源清单模板（含 __INSTALL_PATH__ 占位符）
├── src/                     # PowerShell 资源实现
│   ├── ScoopPackage.ps1
│   ├── ScoopBucket.ps1
│   └── ScoopConfig.ps1
├── scripts/
│   └── install.ps1          # 安装/路径配置脚本
├── examples/
│   └── scoop.yaml
└── test/
    └── dsc-test.yaml
```

### 调试

直接向脚本发送 JSON，在 stdin 中传入参数：

```powershell
'{"name":"git"}' | pwsh -NoProfile -File .\src\ScoopPackage.ps1 get
'{"name":"extras"}' | pwsh -NoProfile -File .\src\ScoopBucket.ps1 get
'{"name":"aria2-enabled"}' | pwsh -NoProfile -File .\src\ScoopConfig.ps1 get
```

三种操作：`get`、`test`、`set`。每个操作从 stdin 读取资源属性，将 JSON 写入 stdout。

### 重新生成资源清单

克隆或移动项目后：

```powershell
.\scripts\install.ps1
```

脚本会将模板中的 `__INSTALL_PATH__` 替换为项目实际绝对路径。

## 许可证

MIT。详见 [`LICENSE`](LICENSE)。
