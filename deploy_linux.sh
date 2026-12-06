#!/usr/bin/env bash
# Qwen3.5-9B / Qwen4-35B-A3B GGUF deployment with KoboldCpp.
# Usage: ./deploy_linux.sh [qwen35|qwen4] [deploy|download|run]

set -Eeuo pipefail
trap 'echo; echo "[ERROR] Failed at line ${LINENO}. See the message above." >&2' ERR

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MODEL_ROOT="${MODEL_ROOT:-$SCRIPT_DIR/models}"
TOOLS_DIR="${TOOLS_DIR:-$SCRIPT_DIR/tools}"
KCPP_VERSION="v1.126.1"
HF_ENDPOINT_PRIMARY="${HF_ENDPOINT:-https://hf-mirror.com}"
HF_ENDPOINT_FALLBACK="https://huggingface.co"
HF_HUB_DISABLE_XET="1"
HF_HUB_DOWNLOAD_TIMEOUT="120"
HF_HUB_ETAG_TIMEOUT="60"
HF_HOME="${HF_HOME:-$SCRIPT_DIR/.hf-cache}"
CPU_THREADS="${CPU_THREADS:-8}"
BATCH_SIZE="${BATCH_SIZE:-128}"
HOST="${HOST:-0.0.0.0}"
KCPP_PASSWORD="${KCPP_PASSWORD:-}"
KCPP_CPU_ONLY="${KCPP_CPU_ONLY:-0}"

MODEL_CHOICE="${1:-}"
ACTION="${2:-deploy}"
if [[ -z "$MODEL_CHOICE" ]]; then
    echo "选择模型："
    echo "  1) Qwen3.5-9B Q4_K_M"
    echo "  2) Qwen4-35B-A3B UD-Q4_K_M"
    read -r -p "请输入 1 或 2 [1]：" answer
    MODEL_CHOICE="${answer:-1}"
    [[ "$MODEL_CHOICE" == "1" ]] && MODEL_CHOICE="qwen35"
    [[ "$MODEL_CHOICE" == "2" ]] && MODEL_CHOICE="qwen4"
fi

case "$MODEL_CHOICE" in
    1|qwen35|qwen3.5|qwen3.5-9b)
        MODEL_CHOICE="qwen35"
        MODEL_NAME="Qwen3.5-9B"
        MODEL_DIR="$MODEL_ROOT/Qwen3.5-9B-Q4_K_M"
        MODEL_FILE_REL="Qwen3.5-9B-Q4_K_M.gguf"
        MODEL_FILE2_REL=""
        MMPROJ_REL="mmproj-BF16.gguf"
        PORT="${PORT:-5002}"
        CONTEXT_SIZE="${CONTEXT_SIZE:-8192}"
        MODEL_REPOS=("unsloth/Qwen3.5-9B-GGUF")
        LAZY_MODE=0
        MIN_DISK_GIB=8
        ;;
    2|qwen4|qwen4-35b-a3b)
        MODEL_CHOICE="qwen4"
        MODEL_NAME="Qwen4-35B-A3B"
        MODEL_DIR="$MODEL_ROOT/Qwen4-35B-A3B-UD-Q4_K_M"
        MODEL_FILE_REL="UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf"
        MODEL_FILE2_REL="UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf"
        MMPROJ_REL="mmproj-F16.gguf"
        PORT="${PORT:-5001}"
        CONTEXT_SIZE="${CONTEXT_SIZE:-4096}"
        MODEL_REPOS=("feeday/Qwen4-35B-A3B-GGUF" "unsloth/Qwen4-35B-A3B-GGUF")
        LAZY_MODE=1
        MIN_DISK_GIB=40
        ;;
    *)
        echo "Unknown model: $MODEL_CHOICE" >&2
        echo "Usage: $0 [qwen35|qwen4] [deploy|download|run]" >&2
        exit 2
        ;;
esac

case "$ACTION" in
    deploy|download|run) ;;
    *) echo "Unknown action: $ACTION (use deploy, download or run)" >&2; exit 2 ;;
esac

MODEL_FILE="$MODEL_DIR/$MODEL_FILE_REL"
MODEL_FILE2=""
[[ -n "$MODEL_FILE2_REL" ]] && MODEL_FILE2="$MODEL_DIR/$MODEL_FILE2_REL"
MMPROJ_FILE="$MODEL_DIR/$MMPROJ_REL"
KCPP_BIN="$TOOLS_DIR/koboldcpp-linux-x64"
KCPP_SHA_CUDA="f41400bfdc972e239af328bd1e88b3aa401b28b54d494a0b55face015ec420d5"
KCPP_SHA_CPU="8d4965038faf8a9244c68370f1cc4cd3642053ed5502e3675bd97eb10d4acfe8"

show_header() {
    echo "============================================================"
    echo " $MODEL_NAME | GGUF | KoboldCpp $KCPP_VERSION"
    echo " Model action: $ACTION | API port: $PORT | Context: $CONTEXT_SIZE"
    echo " Model directory: $MODEL_DIR"
    echo "============================================================"
}

install_system_tools() {
    if ! command -v apt-get >/dev/null 2>&1; then
        echo "[ERROR] This installer currently supports Ubuntu/Debian (apt-get)." >&2
        exit 1
    fi
    local sudo_cmd=()
    if [[ "$(id -u)" -ne 0 ]]; then
        command -v sudo >/dev/null 2>&1 || { echo "[ERROR] Run as root or install sudo." >&2; exit 1; }
        sudo_cmd=(sudo)
    fi
    "${sudo_cmd[@]}" apt-get update
    "${sudo_cmd[@]}" apt-get install -y curl ca-certificates python3 python3-venv python3-pip coreutils
}

install_koboldcpp() {
    mkdir -p "$TOOLS_DIR"
    local asset url expected
    if [[ "$KCPP_CPU_ONLY" == "1" ]] || ! command -v nvidia-smi >/dev/null 2>&1; then
        asset="koboldcpp-linux-x64-nocuda"
        expected="$KCPP_SHA_CPU"
        KCPP_BIN="$TOOLS_DIR/$asset"
        KCPP_BACKEND="--usecpu"
        echo "[INFO] NVIDIA GPU not selected; using CPU-only KoboldCpp build."
    else
        asset="koboldcpp-linux-x64"
        expected="$KCPP_SHA_CUDA"
        KCPP_BIN="$TOOLS_DIR/$asset"
        KCPP_BACKEND="--usecuda"
        echo "[INFO] NVIDIA GPU detected:"
        nvidia-smi
    fi
    url="https://github.com/LostRuins/koboldcpp/releases/download/$KCPP_VERSION/$asset"
    if [[ -f "$KCPP_BIN" ]]; then
        local actual
        actual="$(sha256sum "$KCPP_BIN" | awk '{print $1}')"
        [[ "$actual" == "$expected" ]] || { echo "[WARN] Existing KoboldCpp checksum mismatch; re-downloading."; rm -f "$KCPP_BIN"; }
    fi
    if [[ ! -f "$KCPP_BIN" ]]; then
        echo "[INFO] Downloading KoboldCpp: $url"
        curl -fL --retry 5 --retry-all-errors --connect-timeout 30 "$url" -o "$KCPP_BIN"
        chmod +x "$KCPP_BIN"
    fi
    echo "$expected  $KCPP_BIN" | sha256sum -c -
}

install_hf_cli() {
    mkdir -p "$TOOLS_DIR"
    local venv="$TOOLS_DIR/hf-venv"
    if [[ ! -x "$venv/bin/hf" ]]; then
        python3 -m venv "$venv"
    fi
    "$venv/bin/python" -m pip install --upgrade pip huggingface_hub
    HF_BIN="$venv/bin/hf"
    export HF_HOME HF_HUB_DISABLE_XET HF_HUB_DOWNLOAD_TIMEOUT HF_HUB_ETAG_TIMEOUT
}

verify_model_files() {
    [[ -s "$MODEL_FILE" ]] || return 1
    if [[ -n "$MODEL_FILE2" ]]; then
        [[ -s "$MODEL_FILE2" ]] || return 1
    fi
    [[ -s "$MMPROJ_FILE" ]] || return 1
    return 0
}

download_from_repo() {
    local repo="$1" endpoint="$2"
    export HF_ENDPOINT="$endpoint"
    echo
    echo "[DOWNLOAD] Repository: $repo"
    echo "[DOWNLOAD] Endpoint:   $HF_ENDPOINT"
    mkdir -p "$MODEL_DIR"
    if [[ -n "$MODEL_FILE2_REL" ]]; then
        "$HF_BIN" download "$repo" "$MODEL_FILE_REL" "$MODEL_FILE2_REL" "$MMPROJ_REL" --local-dir "$MODEL_DIR" --max-workers 2
    else
        "$HF_BIN" download "$repo" "$MODEL_FILE_REL" "$MMPROJ_REL" --local-dir "$MODEL_DIR" --max-workers 2
    fi
    verify_model_files
}

show_header
install_system_tools
install_koboldcpp

if [[ "$ACTION" != "run" ]]; then
    install_hf_cli
    mkdir -p "$MODEL_DIR"
    AVAILABLE_GIB="$(df -Pk "$MODEL_DIR" | awk 'END {printf "%d", $4/1024/1024}')"
    if (( AVAILABLE_GIB < MIN_DISK_GIB )); then
        echo "[ERROR] Only ${AVAILABLE_GIB} GiB free; $MODEL_NAME needs at least ${MIN_DISK_GIB} GiB free disk space." >&2
        exit 1
    fi

    DOWNLOADED=0
    for repo in "${MODEL_REPOS[@]}"; do
        for endpoint in "$HF_ENDPOINT_PRIMARY" "$HF_ENDPOINT_FALLBACK"; do
            if download_from_repo "$repo" "$endpoint"; then
                DOWNLOADED=1
                break 2
            fi
            echo "[WARN] Download attempt failed; preserving the cache and trying the next source."
        done
    done
    if [[ "$DOWNLOADED" != "1" ]]; then
        echo "[ERROR] Model download failed or required files are missing." >&2
        echo "For a private Hugging Face repo, export HF_TOKEN before running this script." >&2
        exit 1
    fi
    echo
    echo "[OK] Model files verified:"
    ls -lh "$MODEL_FILE" "$MMPROJ_FILE"
    [[ -z "$MODEL_FILE2" ]] || ls -lh "$MODEL_FILE2"
else
    verify_model_files || {
        echo "[ERROR] Existing model files are incomplete. Run: $0 $MODEL_CHOICE download" >&2
        exit 1
    }
fi

if [[ "$ACTION" == "download" ]]; then
    echo
    echo "[DONE] Download completed. To launch later, run: $0 $MODEL_CHOICE run"
    exit 0
fi

CMD=("$KCPP_BIN" --model "$MODEL_FILE" "$KCPP_BACKEND" --gpulayers -1
     --contextsize "$CONTEXT_SIZE" --threads "$CPU_THREADS"
     --batchsize "$BATCH_SIZE" --ubatchsize "$BATCH_SIZE"
     --usemmap --mmproj "$MMPROJ_FILE" --mmprojcpu
     --host "$HOST" --port "$PORT" --skiplauncher)
if [[ "$LAZY_MODE" == "1" ]]; then
    CMD+=(--lazy-mode on)
fi
if [[ -n "$KCPP_PASSWORD" ]]; then
    CMD+=(--password "$KCPP_PASSWORD")
fi

echo
echo "[START] Starting KoboldCpp..."
echo "[START] OpenAI-compatible API: http://<server-ip>:$PORT/v1"
echo "[START] Stop with Ctrl+C."
if [[ "$HOST" == "0.0.0.0" && -z "$KCPP_PASSWORD" ]]; then
    echo "[SECURITY WARNING] HOST=0.0.0.0 and no KCPP_PASSWORD: anyone who can reach this port may use the model."
fi
printf '[COMMAND]'; printf ' %q' "${CMD[@]}"; printf '\n\n'
exec "${CMD[@]}"