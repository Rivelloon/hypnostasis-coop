HypnostasisCoop Windows local assembly tools — development candidate

Purpose
Build a separate co-op runtime from each friend's own installed Hypnostasis build 27079425.
This is an installation/launch validation result, not a claim that the entire mod is ready for a complete campaign.
No publication, Steam launch-option edit, system installation, or original save migration is performed.

Requirements
- Windows PowerShell 5.1 and Windows .NET Framework (tested with built-in 5.1.26100.9818 / Framework64 v4.0.30319).
- The audited original hypnostasis.exe SHA256:
  d1549a15940eec6fb8ea9680334ad0751dc0d190a1bd5635a413fb520a523c14
- An installed/licensed original game, Steam running and the normal original Steam authentication succeeding.
- A NEW runtime directory outside the Steam game directory and original saves. Its parent directory must exist.
- Space for a locally assembled engine, PCK and native libraries (about the size of the original game).
- No Python, downloaded runtime, third-party dependency or administrator installation is required.

Developer: produce the source-only bundle
Run Windows PowerShell from the delivered tool directory:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-SourceBundle.ps1 -Patch "C:\path\HypnostasisCoop\patch" -Index ".\index.json" -Destination "C:\path\new-source-bundle"

The destination contains ONLY reviewed patch text, index.json, package.json and tools/Coop-Local.ps1 + tools/LocalBuilder.cs.
The audited index describes 19,085 original resources by path, absolute EXE offset, size, MD5 and flags=0.
It contains no resource bodies or encryption key. Its SHA256 is pinned in the tool.
Do not distribute local_key.bin, the original or extracted EXE/PCK/DLL, original game assets, assembled runtimes or profiles.
The packaging helper accepts only .gd/.tscn and project.godot from patch; unknown file types or reparse points are refused.

Friend: local install (replace example paths)
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tools\Coop-Local.ps1" -Action Install -Game "D:\SteamLibrary\steamapps\common\Hypnostasis\hypnostasis\hypnostasis.exe" -Target "D:\Mods\HypnostasisCoop"

ExecutionPolicy Bypass above is for this PowerShell process only. The tool does not change the machine/user policy.
The source game is opened read-only with writes excluded during assembly. Its full SHA is verified first.
Each copied original resource is checked against its indexed MD5. Overrides are snapshotted once.
The builder reproduces build_local.py's PCK2 header, 4/16-byte alignment, source remap removal and exact compact build-manifest JSON.
The engine is the original custom engine prefix. Native DLLs and steam_appid.txt are copied locally from the original installation.
The output is built in a unique sibling staging directory and renamed only after completion; an existing destination is never overwritten.
Failure cleanup deletes only this build call's enumerated staging files, never recursively.

Launch
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tools\Coop-Local.ps1" -Action Launch -Target "D:\Mods\HypnostasisCoop" -Profile "friends"

Default profiles are under D:\Mods\HypnostasisCoop.profiles\friends, outside the runtime.
APPDATA and LOCALAPPDATA are overridden only in the child game process. The game writes to that profile's Roaming\HypnostasisCoop.
The launch tool waits until the game closes; keep its console open. Logs remain under the profile's logs directory.
An explicit -ProfileRoot may select another separate directory; the original installation/save locations are refused.
The runtime's marked files are hash-checked on launch. The normal original Steam initialization is retained.
No offline/authentication bypass, Steam invitation or Steam launch-option change is added by these tools.

Uninstall runtime only
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tools\Coop-Local.ps1" -Action Uninstall -Target "D:\Mods\HypnostasisCoop"

Only the exact path stored in .hypnostasis-coop-install.json is accepted. The runtime must be flat, match its file inventory and hashes,
and contain no links, unknown files or subdirectories. Removal uses exact file deletion, not a recursive directory delete.
Separate profiles/saves are never deleted. Original installation and known original save paths are expressly refused.
If files were manually added/modified or the runtime was moved, removal is refused for review; this is intentional.
This candidate has no in-place update/migration. Build a fresh version into a new target and explicitly reuse the desired separate profile.

Validation scope
See Windows本地安装工具验证记录.txt in the parent deliverable for exact hashes, failures and native startup evidence.
No cross-machine install, unsigned downloaded ZIP/SmartScreen experience, or full campaign completion is claimed.
