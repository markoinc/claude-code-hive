#!/usr/bin/env bash
# transcribe-voice.sh — Transcribe Discord voice messages (.ogg) using whisper-cli
# Uses whisper.cpp (C++) with Metal GPU acceleration — ~2-3 sec per message on M-series
# Usage: transcribe-voice.sh <file.ogg> [--sidecar]
#   --sidecar: also write transcript to <file>.transcript.txt alongside the .ogg
#
# Outputs the transcript text to stdout (no timestamps).
# Exit codes: 0=success, 1=error

set -euo pipefail

WHISPER_CLI="/opt/homebrew/bin/whisper-cli"
MODEL="$HOME/models/ggml-large-v3-turbo-q8_0.bin"
FFMPEG="/opt/homebrew/bin/ffmpeg"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <file.ogg> [--sidecar]" >&2
  exit 1
fi

OGG_FILE="$1"
SIDECAR=false
[[ "${2:-}" == "--sidecar" ]] && SIDECAR=true

if [[ ! -f "$OGG_FILE" ]]; then
  echo "Error: file not found: $OGG_FILE" >&2
  exit 1
fi

if [[ ! -f "$MODEL" ]]; then
  echo "Error: whisper model not found at $MODEL" >&2
  echo "Download: curl -LO https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin" >&2
  exit 1
fi

# Convert .ogg to 16kHz mono wav (whisper-cli needs wav input)
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT
WAV_FILE="$TMPDIR/audio.wav"
"$FFMPEG" -i "$OGG_FILE" -ar 16000 -ac 1 -y "$WAV_FILE" 2>/dev/null

TRANSCRIPT=$("$WHISPER_CLI" \
  --model "$MODEL" \
  -l en \
  --no-timestamps \
  "$WAV_FILE" 2>/dev/null | sed '/^$/d')

if [[ -z "$TRANSCRIPT" ]]; then
  echo "Error: whisper produced no output" >&2
  exit 1
fi

# Write sidecar file if requested
if $SIDECAR; then
  SIDECAR_PATH="${OGG_FILE}.transcript.txt"
  echo "$TRANSCRIPT" > "$SIDECAR_PATH"
fi

# Output transcript to stdout
echo "$TRANSCRIPT"
