# Research Overlay

A native macOS assistant with streamed local Ollama or optional Hugging Face chat. Requires macOS 14+ and Xcode command-line tools. Credentials and conversation stay in memory.

Build with `bash scripts/build-app.sh`. Open `dist/Research Overlay.app`. Start a local Ollama server at `127.0.0.1:11434` or configure a Hugging Face token/model. Demo mode uses a labeled synthetic reply.

## Audio

Start/stop system audio and transcribe short English segments on-device. Grant Screen & System Audio Recording and Speech Recognition permissions. Auto-submit after a pause is optional.

## Window controls

Utility panel and Standard window modes, configurable D/R shortcuts, Keep on top, menu-bar recovery, and experimental capture checks are available. Capture exclusion is not guaranteed.

## Answer formatting

Native Markdown/common-math presentation preserves source answers and literal code. Right-click to copy the readable or original form.

## Diagnostics

Metadata-only lifecycle/request logs and optional compatibility observations are available. They do not log question, answer, audio, or credential content. Export observations before quit.

## Fast inference

Fast is the default; extended Reasoning remains optional. The launcher/app prepares the model and keeps it loaded for one hour after use. See docs/PERFORMANCE.md for measurements, benchmarks, and opt-in integration checks.
