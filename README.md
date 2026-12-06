# Qwen GGUF + KoboldCpp 一键部署

本项目提供 Windows BAT 和 Linux Shell 两套一键脚本，统一部署 **Qwen3.5-9B** 与 **Qwen4-35B-A3B** GGUF 模型。脚本会安装/下载 KoboldCpp、安装 Hugging Face 下载工具、下载模型与视觉投影文件、检查文件完整性，最后启动本地或云端 API 服务。

## 项目文件

```text
Qwen-GGUF/
├── README.md
├── .gitignore
├── deploy_windows.bat   # Windows 10/11 一键部署
├── deploy_linux.sh      # Ubuntu/Debian 一键部署
├── models/              # 自动创建：模型下载目录（不提交到 Git）
├── tools/               # 自动创建：KoboldCpp 与 HF CLI 虚拟环境（不提交到 Git）
└── .hf-cache/           # 自动创建：Hugging Face 下载缓存（不提交到 Git）
```

## 模型和下载来源

| 模型 | 量化 | GGUF 文件 | 视觉投影 | 默认端口 | 默认上下文 |
|---|---|---|---|---:|---:|
| Qwen3.5-9B | Q4_K_M | `Qwen3.5-9B-Q4_K_M.gguf`（约 5.68 GB） | `mmproj-BF16.gguf`（约 922 MB） | 5002 | 8192 |
| Qwen4-35B-A3B | UD-Q4_K_M | 两个分片，合计约 35.2 GB | `mmproj-F16.gguf`（约 899 MB） | 5001 | 4096 |

### Hugging Face 来源

- Qwen3.5-9B 上游：<https://huggingface.co/unsloth/Qwen3.5-9B-GGUF>
- Qwen4-35B-A3B 个人镜像（优先尝试）：<https://huggingface.co/feeday/Qwen4-35B-A3B-GGUF>
- Qwen4-35B-A3B 上游备用：<https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF>
- Hugging Face 镜像站：<https://hf-mirror.com>

下载顺序：先使用 `HF_ENDPOINT`（默认 `https://hf-mirror.com`），失败后切换到 `https://huggingface.co`。Qwen4 会先尝试 `feeday/Qwen4-35B-A3B-GGUF`，如果仓库不可用或缺少脚本要求的文件，再尝试 `unsloth/Qwen4-35B-A3B-GGUF`。脚本会检查 GGUF 和 mmproj 文件是否存在且非空；不会把未核实的个人镜像内容当作已验证文件。

Qwen4 的两个文件必须同时保留：

```text
UD-Q4_K_M/
├── Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf  # 模型主体
└── Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf  # Engram 表
```

KoboldCpp 1.126.1 支持 Qwen4-35B-A3B 的两段式文件结构。启动参数只指定 `00001` 主文件，`00002` Engram 分片必须放在同一目录，由 KoboldCpp 配套读取。

## 推理工具

- 项目：<https://github.com/LostRuins/koboldcpp>
- 固定版本：`v1.126.1`
- Windows NVIDIA：`koboldcpp.exe`
- Windows CPU：`koboldcpp-nocuda.exe`
- Linux NVIDIA：`koboldcpp-linux-x64`
- Linux CPU：`koboldcpp-linux-x64-nocuda`

脚本从 KoboldCpp 官方 GitHub Release 下载对应程序，并按官方 Release 提供的 SHA256 值校验文件。检测到 NVIDIA 驱动（`nvidia-smi`）时默认使用 CUDA 版本；否则使用 CPU 版本。可通过 `KCPP_CPU_ONLY=1` 强制选择 CPU 版本。

## Windows 使用方法

1. 安装 Windows 10/11。脚本需要 Python 3.10+；未检测到 Python 时会尝试通过 `winget` 安装 Python 3.12。
2. 下载或克隆本项目。
3. 双击 `deploy_windows.bat`，按菜单选择模型；默认执行“下载并启动”。

也可以在 CMD 中指定模型和操作：

```bat
rem 下载 Qwen3.5-9B 并启动
deploy_windows.bat qwen35 deploy

rem 只下载 Qwen4-35B-A3B，不启动
deploy_windows.bat qwen4 download

rem 使用已下载的 Qwen4-35B-A3B 直接启动
deploy_windows.bat qwen4 run
```

## Linux 使用方法

适用于 Ubuntu/Debian。脚本会安装 curl、Python、venv 等系统依赖，并自动选择 CUDA 或 CPU 版 KoboldCpp。

```bash
chmod +x deploy_linux.sh

# 下载 Qwen3.5-9B 并启动
./deploy_linux.sh qwen35 deploy

# 只下载 Qwen4-35B-A3B
./deploy_linux.sh qwen4 download

# 使用已下载的 Qwen4-35B-A3B 直接启动
./deploy_linux.sh qwen4 run
```

不带参数运行会显示模型选择菜单。`deploy` 是默认操作。

### 云平台 / T4 启动

Linux 默认监听 `0.0.0.0`，便于云平台映射端口。建议设置访问密码后再开放端口：

```bash
KCPP_PASSWORD='请替换为足够长的随机密码' ./deploy_linux.sh qwen4 deploy
```

云平台还需要在控制台开放对应 TCP 端口：Qwen3.5-9B 为 `5002`，Qwen4-35B-A3B 为 `5001`。Windows 默认只监听 `127.0.0.1`，用于本机访问。

## 常用配置

脚本支持通过环境变量覆盖默认设置：

| 变量 | 默认值 | 作用 |
|---|---|---|
| `MODEL_ROOT` | 项目目录下 `models/` | 模型保存位置 |
| `TOOLS_DIR` | 项目目录下 `tools/` | KoboldCpp / Python venv 保存位置 |
| `HF_ENDPOINT` | `https://hf-mirror.com` | 首选 Hugging Face 下载站点 |
| `HF_TOKEN` | 空 | 私有 Hugging Face 仓库的访问令牌 |
| `KCPP_PASSWORD` | 空 | KoboldCpp API 密码 |
| `KCPP_CPU_ONLY` | `0` | 设为 `1` 强制使用 CPU 版 KoboldCpp |
| `CPU_THREADS` | `8` | CPU 线程数 |
| `BATCH_SIZE` | `128` | Prompt batch / physical batch |

Linux 还支持 `HOST`、`PORT`、`CONTEXT_SIZE`、`HF_HOME`。Windows 可通过 `KCPP_HOST`、`PORT_OVERRIDE`、`CONTEXT_SIZE_OVERRIDE` 覆盖监听地址、端口和上下文。

## 默认启动参数

| 参数 | Qwen3.5-9B | Qwen4-35B-A3B |
|---|---:|---:|
| GPU offload | 自动（`--gpulayers -1`） | 自动（`--gpulayers -1`） |
| Context | 8192 | 4096 |
| Batch / UBatch | 128 / 128 | 128 / 128 |
| MMAP | 开启 | 开启 |
| Vision projector | CPU 加载 | CPU 加载 |
| Lazy Mode | 默认自动 | `--lazy-mode on` |

Qwen4-35B-A3B UD-Q4_K_M 下载约 35.2 GB，连同视觉投影文件建议至少预留 40 GB 磁盘空间。T4 16 GB 显存 + 32 GB 系统内存属于紧张配置；`--lazy-mode on`、MMAP 和自动 GPU 分层有助于降低加载压力，但不能保证所有上下文和并发设置都能稳定运行。系统内存建议 64 GB 或以上，出现内存不足时先降低上下文和 batch。

## API 地址

KoboldCpp 启动后提供兼容接口：

- Qwen3.5-9B：`http://127.0.0.1:5002/v1`
- Qwen4-35B-A3B：`http://127.0.0.1:5001/v1`
- Chat Completions：`/v1/chat/completions`

Linux 云端请将 `127.0.0.1` 替换为云平台映射地址。不要在没有密码或访问控制的情况下将服务端口暴露到公网。

## 说明

- 脚本只下载模型文件，不会将几十 GB 的 GGUF 文件提交到 GitHub 仓库。
- 重新运行下载命令会复用 Hugging Face 缓存和已下载文件；不要为了重试而删除模型目录。
- 若 `feeday` 仓库是私有仓库，请先设置 `HF_TOKEN`；若仓库内文件路径与上表不同，脚本会回退到 Unsloth 上游仓库。
- KoboldCpp 的版本、下载资产名和 SHA256 均在脚本中固定；升级时应同步更新版本号和校验值。