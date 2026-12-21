# Privacy Policy for HoloLensEmulatorPatch

Last updated: December 21, 2026

HoloLensEmulatorPatch is published by Turbolego. This policy describes the
HoloLensEmulatorPatch control panel and its compatibility helper. Microsoft
Windows, the Microsoft Store, Hyper-V, the HoloLens Emulator, and apps running
inside the emulator are separate products or services.

## Information used by the app

To launch and troubleshoot the emulator, the control panel checks information
on your device, including configured file paths, file availability, whether
the app is running as an administrator, the emulator VM state, and XDE process
identifiers and executable paths. The setup-status row also reads local file
hashes to identify the supported original XDE build and detect the expected
patched files. Paths may contain your Windows username.
When you build a patched copy, the app verifies the selected Microsoft XDE
source files and copies the files it patches into the selected destination;
it does not modify the installed Microsoft originals. The launcher checks the
emulator files and image, and records build and launch messages and errors.

If you choose to install the Copilot skill, the control panel checks the skill
files and stores the selected patch repository path in your user profile. The
path may contain your Windows username. The skill files and path remain on your
device until you remove them; uninstalling the app may not remove them.

The compatibility helper inspects host network adapter information, including
MAC addresses, IPv4 addresses, and subnet masks, to identify the emulator's
network connection. These values are used locally for compatibility; they are
not sent to Turbolego by the helper.

## Local logs and retention

The control panel displays diagnostics and launch messages on your device.
Build and launcher logs are written under
`%LOCALAPPDATA%\Microsoft\HoloLensEmulatorPatch\Logs`. They may contain file
paths, usernames in those paths, process IDs, timestamps, and error details.
The app does not automatically delete these logs; you can delete the log files
yourself when you no longer need them. Uninstalling the app may not remove
them. Review and remove sensitive information before sharing logs for support.

The emulator's virtual disk and guest data are managed separately by the
emulator and Hyper-V; this app does not delete them when it is uninstalled.

## Collection and sharing

The control panel and compatibility helper do not send diagnostic data to
Turbolego and do not include Turbolego analytics or advertising. They do not
require an account. If you choose to contact Turbolego or share logs, the
information you provide is used to respond to your request; do not include
information you do not want to share.

Windows, Microsoft Store, GitHub Copilot, the HoloLens Emulator, and apps or
services you use within it may handle information or connect to networks
independently of this app. Their own privacy terms apply. For Microsoft products
and services, see the [Microsoft Privacy Statement](https://privacy.microsoft.com/privacystatement).

## Contact and changes

For privacy questions, contact Turbolego using the contact links on the
[Turbolego GitHub profile](https://github.com/turbolego).

This policy may be updated when the app or its data practices change. The
latest version will be made available at the app's privacy policy location,
with an updated date.
