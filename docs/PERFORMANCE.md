# Local response latency

Version 0.3.0 keeps Qwen 3.5 4B and the existing app/window architecture. The main latency reduction comes from making extended reasoning optional and shortening the answer requested for simple questions. No canned arithmetic answers or answer cache were added.

## Profiles

| Setting | Fast (default) | Reasoning |
| --- | --- | --- |
| Extended thinking | Off | On |
| Output limit | 768 tokens | 4,096 tokens |
| Prompt | Short answer for simple questions; essential steps otherwise | Worked steps, verification, final answer |
| Context | 4,096 tokens | 4,096 tokens |
| Model residency | 1 hour after use | 1 hour after use |

The launcher loads the weights before opening the app, and app startup can prepare the model independently. The UI distinguishes preparation from question answering. A stopped server, machine restart, or expiration of residency means another warm-up is needed. Keeping a model loaded consumes memory; the one-hour interval is intentional rather than an indefinite background residency.

## Measurements on this Mac

Apple M5, 16 GB memory, Ollama 0.40.21, qwen3.5:4b, local Metal/MLX inference. Ordinary desktop testing; these timings do not establish performance in a locked assessment or on another machine.

| Measurement | Observed result |
| --- | --- |
| Previous settings, two plus two, including cold load | 56.128 s complete; 49.241 s to first answer text |
| Fast, three prepared-model repetitions | 0.749 / 0.397 / 0.315 s complete |
| Fast, first text in those repetitions | 0.487 / 0.155 / 0.085 s |
| Separate model warm-up after unloading | 3.683 s |
| First Fast question after that warm-up | 0.471 s complete; 0.208 s to first text |
| Native Swift client, including health check and streaming callbacks | About 0.5 s complete |
| Seven basic math checks, concise Fast prompt | 7/7; 1.377–3.649 s complete |

The previous-settings run included 4.225 s loading; Fast repetitions used an already-loaded model. Consequently this table separates cold startup from prepared-model response time rather than treating them as identical conditions. Multi-step answers produce more tokens and can exceed the 1–2 second target even though their first text arrives sooner. Difficult math can still benefit from the slower Reasoning profile.

The seven known-answer cases cover arithmetic, a linear equation, quadratic roots, a definite integral, elementary probability, combinations, and a discount/tax calculation. They are not a general math benchmark. The test uses deterministic decoding; the app uses temperature 0.2, so wording and timings vary.

## Reproduce

Start the project-local server in another terminal:

```sh
bash scripts/start-local-model.sh
```

Then run:

```sh
python3 scripts/warm-local-model.py
python3 scripts/benchmark-local-latency.py --profile fast --repeat 3
python3 scripts/check-fast-math.py
```

To include a slow original-settings comparison, use `--profile compare`. JSON results are written under the ignored `.local-model/` directory. The question/answer text in these reports is deliberately synthetic test content; normal application event logs continue to exclude question and answer text.

Run offline tests:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" swift test --disable-sandbox --build-system native --cache-path "$PWD/.build/cache"
```

Run the native-client integration check with a prepared local model:

```sh
RUN_LOCAL_LATENCY_CHECK=1 LOCAL_LATENCY_REPORT="$PWD/.local-model/native-latency.json" CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" swift test --disable-sandbox --build-system native --cache-path "$PWD/.build/cache" --filter LocalLatencyIntegrationTests
```

The integration check is skipped unless explicitly enabled. It exercises the same Swift client as the app, including the local model inventory check. Desktop automation opened the new Fast UI, but its input actions were rejected by the automation service's user-change safeguard; no successful UI-submission timing is claimed for that attempt.

## Subsequent desktop UI check

A later actual desktop run accepted typed input and returned `2 + 2 = 4` in 5.9 seconds on the first request, then `7 + 8 = 15` in 0.5 seconds (first text at 0.3 seconds). Utility panel mode remained selected and Keep on top was restored. This validates the normal desktop input/submission path; it is not a locked-session timing measurement.
