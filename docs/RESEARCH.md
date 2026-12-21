# Optional compatibility research

Bypass began as an assessment-security research prototype. These controls are retained for controlled comparisons; the project's main focus is now a free, open-source local assistant for meetings, conversations, preparation, and study.

The **Research** tab records observations at different stages, including before launch, browser open/login, an active practice assessment, and after exit. Overlay visibility, input, audio, and local inference are separate observations. Exports include browser/app versions, process IDs, window mode, and local server health. Export before quitting; the observation list itself remains in memory.

The **Capture checks** tab requests the legacy public AppKit window-sharing exclusion and records receiver-side results for Meet, Zoom, and Teams. The request is not a reliable guarantee across capture paths. Follow the [capture protocol](CAPTURE-TESTS.md); window/tab-only sharing can omit a separate assistant regardless of exclusion settings.

A visible window is not evidence that keyboard interaction or inference is usable. Likewise, reaching a login/Canvas landing page does not establish behavior during an active assessment. Keep those stages separate in any recording or report.

For a repeatable test, record the app/window/provider settings, type a synthetic question, retain its full answer and timing, and exercise hide/show for at least 60 seconds. Compare Standard window and Utility panel with the same configuration. Keep the original recording and exported observations. Do not record credentials or unrelated personal information.

The app uses ordinary public window APIs. It does not patch the OS, hide its process identity, or continuously fight other applications for focus. A university-provided test environment may behave differently from the desktop; record what actually happens rather than inferring universal compatibility.
