# Bypass

**A free, open-source, local-first alternative to Cluely for macOS.**

Bypass puts a small AI assistant alongside your work: ask a question, transcribe system audio, and get streamed answers without leaving the conversation. Local inference runs on your own Mac, with no app subscription or required cloud API key.

The primary goal is a practical companion for meetings, conversations, interview preparation, and study. The project began as an assessment-security research prototype; that research is now a secondary, optional part of the app.

Bypass is an independent project maintained by **M Hisan Usman**. It is not affiliated with, endorsed by, or derived from Cluely. The application code is licensed under the [Apache License, Version 2.0](LICENSE); downloaded runtimes and models retain their own licenses.

## What works today

- Native SwiftUI/AppKit overlay with a utility-panel mode, a normal-window baseline, and a Keep on top control.
- Local Qwen 3.5 4B inference through Ollama; optional Hugging Face inference.
- Fast and Reasoning response profiles, streamed answers, startup model preparation, and response-time indicators.
- Start/stop system-audio capture with on-device English transcription and optional submission after a pause.
- Native formatting for Markdown and common math notation, with readable/original copy options.
- Global show/hide shortcuts and a menu-bar control.
- Local, content-free diagnostics and optional compatibility-study exports.

**Current boundaries:** macOS only; text questions and system audio only. Screen understanding/OCR, durable meeting history, summaries, calendar sync, and knowledge-base integrations are not implemented. English transcription uses short recognition segments and may need to be restarted. The project does not claim Cluely feature parity, universal capture exclusion, or process invisibility.

## Why an alternative to Cluely?

[Cluely](https://cluely.com/) describes a live assistant for interviews and meetings, including in-call questions and meeting notes. Its [documentation](https://docs.cluely.com/feature/liveinsights) describes live insights, an AI chat bar, audio controls, and show/hide behavior. Its [pricing](https://cluely.com/pricing) includes both free and paid tiers.

Bypass focuses on inspectable source, local model execution, no mandatory app subscription, and control over the model/provider. Running the local model has no provider inference charge; hardware, electricity, downloads, and optional cloud services still have their own costs.

| Capability | Bypass today | Direction |
| --- | --- | --- |
| Typed, streamed AI assistance | Implemented | Broader conversational workflows |
| Local inference without an API key | Implemented | More model choices and tuning |
| System-audio transcription | On-device English, short segments | Longer sessions and better turn handling |
| Show/hide and floating panel | Implemented | Better desktop polish |
| Meeting summaries and saved history | Not implemented | Planned |
| Screen context / OCR | Not implemented | Planned |
| Calendar and knowledge integrations | Not implemented | Future exploration |

## Requirements

- macOS 14 or newer and Xcode command-line tools.
- Apple Silicon with 16 GB memory is the tested configuration; timings will vary on other machines.
- About 5 GB free for the project-local runner/model, plus build space.
- Screen & System Audio Recording and Speech Recognition permission for audio transcription. Typed chat does not require these audio permissions.

There are no third-party Swift package dependencies. The model runner and weights are downloaded separately and are excluded from Git.

## Install and run

```sh
git clone https://github.com/hisan-usman/bypass-si.git
cd bypass-si
bash scripts/install-local-model.sh
bash scripts/build-app.sh
open scripts/run-local.command
```

The installer downloads the pinned official Ollama macOS runner and Qwen 3.5 4B into `.local-model/`. It uses a temporary local server for installation if one is not already running, then stops the server it started. It does not install a login service.

The launcher starts the normal server terminal if needed, prepares the model, and opens the app. Keep the server terminal open; Control-C stops it. Internally, the executable and app bundle retain the names `ResearchOverlay` and `Research Overlay.app` for compatibility with the existing project layout and permission identity.

For manual startup, run `bash scripts/start-local-model.sh` in one terminal and `open "dist/Research Overlay.app"` in another. Open **Model → Prepare local model** if you need to prepare it again.

## Use

1. Keep **Local · Ollama**, `qwen3.5:4b`, and **Fast** selected for the default local experience.
2. Type a question and choose **Send question**, or press Command-Return.
3. Use **Reasoning (slower)** for questions that benefit from extended thinking. Longer answers and harder problems will take longer.
4. For audio, explicitly start capture. Review the transcript or enable auto-submit after a pause. Capture includes audio from other apps, not just one chosen meeting.

The global defaults are **Command-Option-Shift-D** to show and **Command-Option-Shift-R** to hide. Change the modifier combination in **Model**. Plain Command-D/R already have common app meanings. Shortcuts require the app to remain running and may be intercepted by other software.

The Hide button and red close button hide the window without quitting. The **Math** menu-bar item or Dock icon restores it. Use Quit to exit. Hiding does not stop an active answer or audio capture; use the separate stop controls.

For cloud inference, select **Hugging Face** and enter a provider-supported model ID and token. The token stays in memory. Cloud requests send the current conversation to the selected provider and may incur provider charges. Never commit API keys.

## Performance

On the tested M5 / 16 GB Mac, prepared-model simple queries completed in roughly **0.3–0.8 seconds** in a small benchmark. A native Swift-client check completed in **0.51 seconds**. Startup preparation took about **3.7 seconds**; an actual first desktop request also showed a **5.9-second** initial delay, followed by a **0.5-second** query.

These are measured examples, not a universal latency guarantee. Seven basic math smoke checks passed in Fast mode, taking roughly 1.4–3.6 seconds for complete answers. Accuracy on harder math is not established by those checks. See [performance measurements and reproduction steps](docs/PERFORMANCE.md).

## Privacy and limitations

Local requests go to `127.0.0.1:11434`; the project server disables Ollama cloud inference. The native English transcription path requires on-device recognition and reports an error instead of falling back to cloud speech recognition. The app does not save raw screen frames or audio files.

Conversation, transcripts, credentials, and study observations remain in memory until quit unless you explicitly copy/export them. Diagnostics contain timestamps, process IDs, phases, and error/visibility metadata, not question text, answers, tokens, or audio. Synthetic benchmark scripts intentionally save their own test questions/answers under `.local-model/`.

Capture exclusion is an experimental public AppKit request, not a promise of invisibility. Meeting-app capture behavior varies. Legacy research controls are documented in [research notes](docs/RESEARCH.md) and the [capture protocol](docs/CAPTURE-TESTS.md); they are not the product's main focus.

Use audio capture and assistance with the knowledge and permission of the people and organizations involved.

## Development and checks

Run the same checks used for pull requests:

```sh
bash scripts/check.sh
```

The required **macOS checks** GitHub Actions job runs the offline regression
suite, checks shell/Python syntax and the app plist, then builds and verifies the
signed release bundle. It runs for every pull request targeting `main`, including
documentation changes, and for pushes to `main`. It needs no API token, model
download, audio permissions, or running Ollama server. The hardware-dependent
local latency integration test remains opt-in.

`main` requires a pull request and a passing **macOS checks** result against an
up-to-date base branch before merging. This applies to administrators too;
approvals from another collaborator are not required. Force pushes and branch
deletion are disabled. Keep the required job name stable when editing CI.

For individual development steps:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" swift test --disable-sandbox --build-system native --cache-path "$PWD/.build/cache"
bash scripts/build-app.sh
```

The offline suite covers formatting, window configuration, streaming events, and provider/profile behavior. A separate opt-in test exercises a prepared local model; see [performance docs](docs/PERFORMANCE.md). The app is locally ad-hoc signed, not a notarized public distribution.

## Roadmap

Improve meeting-session continuity, summaries and exports, context controls, accessibility, setup/release packaging, and model selection. Keep local inference and an understandable privacy model central as the app grows.

## License and attribution

The application code is licensed under Apache 2.0. See [LICENSE](LICENSE) and
[NOTICE](NOTICE), which identifies M Hisan Usman and the project repository.
Redistribution must comply with Apache 2.0, including its applicable license,
change-notice, and attribution requirements. Downloaded models and runtimes
retain their own licenses.

## Citation

If Bypass supports your research, publication, presentation, or demonstration,
please cite the project and link to this repository. This is a citation request,
not an additional condition of the Apache 2.0 license.

Suggested citation:

> M Hisan Usman. *Bypass* [Computer software].
> https://github.com/hisan-usman/bypass-si

For reproducibility, include the release version or full commit SHA you used
and your access date.

```bibtex
@software{usman_bypass,
  author = {{M Hisan Usman}},
  title = {Bypass},
  url = {https://github.com/hisan-usman/bypass-si},
  note = {Specify the release version or commit SHA and access date used}
}
```
