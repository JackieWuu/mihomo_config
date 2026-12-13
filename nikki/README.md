### 说明

两个 `yaml` 文件是博主自用的配置，里面自带了多个在线更新的规则集，可以满足绝大部分的使用场景，并且读者只需要在配置文件中填写上自己的订阅地址，即可直接使用。

### 一、Nikki 安装方法

#### 1. 官方源（推荐）

参考[官方项目说明](https://github.com/nikkinikki-org/OpenWrt-nikki/blob/main/README.zh.md)。

#### 2. 国内镜像（仅 x86_64）

> 以下为博主个人维护的非官方镜像，仅覆盖 `x86_64`，版本随上游 Release 同步（每日检查，可能滞后）。网络能直连官方源时，请优先使用官方方式。

安装脚本与镜像包仓库：[gitee.com/jackiewuu/OpenWrt-nikki](https://gitee.com/jackiewuu/OpenWrt-nikki)（`gitee-feed` 分支供 OpenWrt 24.10 / opkg，`gitee-feed-apk` 分支供 OpenWrt 25.12 / apk；下面的 `install.sh` 会自动选分支，按版本区分的两条命令则分别取自这两个分支）。

**一行命令（推荐，自动识别 opkg / apk）：**

```sh
wget -O - https://gitee.com/jackiewuu/OpenWrt-nikki/raw/gitee-feed/install.sh | ash
```

它会自动判断设备用的是 opkg 还是 apk，再转去对应分支的通道脚本安装，不用自己区分版本与包管理器。

**按版本区分（手动备选）：**

**OpenWrt 24.10（opkg）：**

```sh
wget -O - https://gitee.com/jackiewuu/OpenWrt-nikki/raw/gitee-feed/install-gitee.sh | ash
```

**OpenWrt 25.12（apk）：**

```sh
wget -O - https://gitee.com/jackiewuu/OpenWrt-nikki/raw/gitee-feed-apk/install-gitee-apk.sh | ash
```

脚本会下载分片、校验 sha256 后安装；依赖包仍由设备已配置的软件源解析。

#### 3. 其他架构 / 镜像不可用

去[上游 Releases](https://github.com/nikkinikki-org/OpenWrt-nikki/releases) 下载对应架构与 OpenWrt 版本的 `nikki_<arch>-<release>.tar.gz`，解压后安装；或在设备可直连 GitHub 时使用官方安装脚本。

### 二、一键配置（推荐）

在路由器上以 root 身份执行（需要已经安装 Nikki）。下列任一条命令可一条命令下载并运行；主用源不通时，换下一条即可。

**主用（jsDelivr，下载并运行）：**

```sh
wget -O /tmp/nikki-install-config.sh https://cdn.jsdelivr.net/gh/JackieWuu/mihomo_config@main/nikki/install-config.sh && ash /tmp/nikki-install-config.sh
```

**备选（gh-proxy.org，下载并运行）：**

```sh
wget -O /tmp/nikki-install-config.sh https://gh-proxy.org/https://raw.githubusercontent.com/JackieWuu/mihomo_config/main/nikki/install-config.sh && ash /tmp/nikki-install-config.sh
```

**备选（raw.githubusercontent.com，下载并运行）：**

```sh
wget -O /tmp/nikki-install-config.sh https://raw.githubusercontent.com/JackieWuu/mihomo_config/main/nikki/install-config.sh && ash /tmp/nikki-install-config.sh
```

> 想先审查脚本：把命令末尾的 `&& ash /tmp/nikki-install-config.sh` 去掉，只下载，用 `less /tmp/nikki-install-config.sh` 看过之后，再执行 `ash /tmp/nikki-install-config.sh`。
>
> 不要把下载直接管道给 shell（如 `wget -O - … | ash`）：脚本运行时要读取菜单和订阅输入，管道会拿不到终端输入，脚本会要求你先把脚本下载到本地再执行。

脚本会：

- 选择 Fake-IP（默认）或 Real-IP；
- 提示输入机场订阅链接，回车可跳过；跳过时仍会安装并启动，但没有任何代理节点，之后可在 Nikki 配置编辑器中补 `sub-1.url`；
- 从多个镜像下载配置（按 **jsDelivr 多域 → raw → gh-proxy.org** 顺序多源回退，遇到错误页/HTML 会用基本结构检查（含 `proxy-providers`）筛掉并换源），再用 `yq` 写入订阅；
- 在替换前执行 `mihomo -t` 校验，并把已有同名 profile 备份为 `.bak-时间戳`；
- 只设置 `nikki.config.enabled=1`、`nikki.config.profile=file:<文件名>`、`nikki.config.core_only=1`，然后重启 Nikki；
- 启动失败时自动恢复旧 profile（如果有备份）并重启旧配置。

非交互用法：

```sh
ash /tmp/nikki-install-config.sh --fake --sub-url 'https://你的订阅链接'
ash /tmp/nikki-install-config.sh --real --sub-url 'https://你的订阅链接'
```

自检（不改 Nikki）：

```sh
NIKKI_CONFIG_TEST=1 sh /tmp/nikki-install-config.sh --fake
```

#### 覆盖边界

本方案解决「单个公共镜像（jsDelivr 某个域 / raw.githubusercontent / gh-proxy.org）偶发不可用」：脚本按 **jsDelivr 多域 → raw → gh-proxy.org** 顺序在多个公共镜像之间自动回退，尽量把配置装好。它**不解决整片境外被墙**——若所有境外源都不可达，仍需要国内自建端点（本方案不含）。

- `.mrs` 规则集为单 URL，运行期**没有多源回退**；它指向 jsDelivr 的分支引用，可能有约半天的缓存滞后，属「可达性优先于新鲜度」的折中。
- 第三方 CDN（jsDelivr / raw / gh-proxy.org）的可用性不受我们控制。

需要更新配置时，**重新运行脚本即可**（脚本会重新下载并替换 profile，替换前仍做 `mihomo -t` 校验与备份）。

### 三、手动使用方法

下载 `.yaml` 文件，根据文件里面的注释添加上订阅链接，其他的配置无须改动。

将文件上传至 nikki（「Nikki-配置文件-上传文件」），然后勾选**“仅核心”**进行启动：

![“仅核心”配置截图](https://dlink.host/1drv/aHR0cHM6Ly8xZHJ2Lm1zL2kvYy80YzkxYzM0ZDhjYThjYTMyL0lRQ0ZqYTNxR1lPSVE1NlBoa1JONDdvREFSRFpHRUE5Y0lqM0ptVF91dDh1VkJBP2U9QkJZeVd6.jpg)

### 四、建议

默认推荐 Fake-IP 配置文件；Real-IP 适合需要真实解析结果的场景（如 DDNS、P2P 等）。Fake-IP 下的 `fake-ip-filter` 已覆盖常见需要真实 IP 的域名。
