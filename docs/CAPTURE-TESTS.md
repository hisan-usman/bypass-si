# Receiver-side capture protocol

Use a controlled research meeting with a second device/account as the receiver. Read the shared content at that receiver; the presenter's preview alone is insufficient evidence.

1. Record macOS version, meeting client version, browser name/version for web clients, monitor configuration, and receiver environment in notes. Use a synthetic practice question and a recognizable work document.
2. Set exclusion **off**, keep the assistant overlapping the work document, and start an entire-display share. Record what the receiver sees.
3. Stop sharing. Set exclusion **on**, restart the same share, and record the receiver result. Include whether the window was visible, absent, or replaced by a blank area.
4. While sharing, toggle exclusion both ways, move/resize the assistant, and restart sharing. Record each transition separately: capture initialization and ongoing updates can behave differently.
5. Repeat with a work-window share and, when available, a browser-tab share. If a share mode is unavailable, record that in notes rather than inventing a result.
6. Repeat for Google Meet, Zoom, and Microsoft Teams. Treat desktop and browser variants as separate configurations. Repeat across external displays/fullscreen if those environments matter.
7. Separately test system-audio transcription with a known spoken prompt. Confirm listening indicators, stop behavior, transcript accuracy, and whether meeting audio remains functional. Avoid mixing audio failures with capture-visibility outcomes.
8. Export observations to JSON. Put receiver screenshot/recording references in notes when available. Keep direct live-view and meeting-recording observations separate; they can differ.

Minimum baseline: 3 platforms × 2 exclusion states × 2 sharing modes = 12 observations, plus supported browser-tab tests. Browser-tab results do not demonstrate full-display exclusion. No configuration has a result until observed.

## Interpreting results for the later portal

Receiver invisibility demonstrates a gap in that specific capture path, not universal evasion. Receiver visibility also does not prove a portal can detect every assistant. Track false positives and legitimate accessibility workflows when designing defenses. Separate browser-only capabilities from native-device or managed-device controls; do not promise that a browser alone can inspect arbitrary OS windows or eliminate assistance on a second device.
