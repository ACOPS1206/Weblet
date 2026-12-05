# Verification checklist

The following are expected behaviors, not claims of completed device testing.

- Generate the Xcode project and build for a generic iOS device using the CI workflow.
- Sign and install the unsigned IPA using a compatible signing tool.
- Import Examples/Demo as a folder; verify styling, module execution, JSON fetch and tap interaction.
- Open Console; verify info and log entries, error and unhandled rejection messages, and Clear.
- Import a standalone HTML document; verify inline script execution.
- Rename and delete an imported project, relaunch and check the library.
- Turn off Wi-Fi and cellular and run the demo again.
- Verify project assets cannot escape the served root using ../, encoded dot segments, symlinks or backslashes.
- Confirm listener is inaccessible from another device on the LAN and stops after closing the viewer.
- Confirm POST is rejected and HTTP HEAD returns Content-Length without body.
- Test malformed HTTP requests, oversized files, and external navigation.
- Test on iPhone and iPad with portrait and landscape layout.
