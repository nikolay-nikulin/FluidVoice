# Fork Maintenance & Build Instructions (for Agents)

This fork (`origin`: `nikolay-nikulin/FluidVoice`) extends upstream (`upstream`: `altic-dev/FluidVoice`) with custom GGUF speech model support and `transcribe.cpp` `v0.6.0` (needed for models such as `gigaam-v4-e2e-rnnt-Q5_K_M`).

## Remotes

- `upstream`: `https://github.com/altic-dev/FluidVoice.git` (original repository)
- `origin`: `git@github.com:nikolay-nikulin/FluidVoice.git` (this fork)
- `orhanveli`: read-only reference (`push` disabled)

## Branch Stack

1. `main` — clean mirror of `upstream/main`.
2. `feat/custom-speech-models` — custom GGUF model support (`CustomSpeechModel`, `CustomGGUFProvider`, `CustomSpeechModelInspector`, downloader, UI).
3. `feat/transcribe-cpp-0.6` — branched on top of `feat/custom-speech-models`; switches `transcribe-cpp-swift` to `Vendor/transcribe-cpp-swift` (`v0.6.0`) and updates `CustomSpeechModelInspector.swift` (`try model.capabilities`).

Because `feat/transcribe-cpp-0.6` sits on top of `feat/custom-speech-models`, it is the **final integrated branch** used for building.

## Updating on Top of Fresh Upstream

When asked to update the fork to the latest upstream and build:

1. Fetch upstream:
   ```bash
   git fetch upstream
   ```

2. Fast-forward `main` (if checked out in a worktree, update it there) and push to `origin`:
   ```bash
   git checkout main
   git merge --ff-only upstream/main
   git push origin main
   ```

3. Merge `upstream/main` into `feat/custom-speech-models`:
   ```bash
   git checkout feat/custom-speech-models
   git merge upstream/main
   ```
   - Resolve any merge conflicts while preserving the custom GGUF model feature.
   - Push updated branch: `git push origin feat/custom-speech-models`.

4. Merge `feat/custom-speech-models` into `feat/transcribe-cpp-0.6`:
   ```bash
   git checkout feat/transcribe-cpp-0.6
   git merge feat/custom-speech-models
   ```
   - Verify `Package.swift` and `Fluid.xcodeproj/project.pbxproj` still reference the local `Vendor/transcribe-cpp-swift` package (`v0.6.0`).
   - Verify `Sources/Fluid/Services/CustomSpeechModels/CustomSpeechModelInspector.swift` uses `try model.capabilities`.
   - Push updated branch: `git push origin feat/transcribe-cpp-0.6`.

## Building (Signed Local Build)

The `chore/fork-release-build` branch is **not** needed for signed local builds and should **not** be merged (it hardcodes another developer's `DEVELOPMENT_TEAM` and `dev.spikeweb.FluidVoice` bundle ID).

### One-Time Signing Setup (Free Personal Team)

1. Open **Xcode → Settings → Accounts** and sign in with any Apple Account (no paid Apple Developer membership required).
2. Click **Manage Certificates…** → `+` → **Apple Development**.
3. If you have multiple teams in Keychain, export `FLUIDVOICE_DEVELOPMENT_TEAM=<10-char-Team-ID>`.

### Build Command

Run from the root of the `feat/transcribe-cpp-0.6` worktree:

```bash
./build.sh
```

`build.sh` automatically detects your `Apple Development` certificate and team, builds `DerivedData/Build/Products/Debug/FluidVoice Debug.app`, and re-signs `CTranscribe.framework` so macOS preserves Accessibility, Microphone, and Screen Recording permissions across rebuilds.

*(Fallback without signing, if no certificate is available: `./build.sh unsigned`.)*
