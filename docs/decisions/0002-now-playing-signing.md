# 0002 · Now Playing via mediaremote-adapter works with ad-hoc signing (once quarantine is stripped)

- Status: **Accepted** (M0, 2026-11-28)
- Context: PLAN.md §3.2, §6.5, §11 ("M0 must verify"), §13 risk register

## Question

Since macOS 15.4, `MediaRemote.framework` returns nothing to unentitled processes. mediaremote-adapter
gets around this by having `/usr/bin/perl` (an Apple platform binary, `com.apple.perl`, which MediaRemote
trusts) `dlopen` a small framework and call into it. Does that still work on **macOS 27.2.1** when the
framework and the host app are only **ad-hoc signed**, as Zenith's free DMG will be?

## Answer

**Yes**, with one condition: the framework must not carry `com.apple.quarantine`.

| Case (all on macOS 27.2.1, M1 Pro) | Result |
|---|---|
| Ad-hoc signed framework, `perl … test` | exit 0 (entitled) |
| Ad-hoc signed framework, `perl … get` while a test track plays | Full payload: title, artist, duration, elapsed, `playing: true`, supported commands, PID |
| Same, spawned by an **ad-hoc signed, hardened-runtime** host (`flags=0x10002(adhoc,runtime)`), the way Zenith will spawn it | Full payload, identical |
| Same framework with `com.apple.quarantine` set (as after a browser/DMG download) | **Fails**: `dlopen … code signature … not valid for use in process: library load disallowed by system policy` |
| Same file after `xattr -d com.apple.quarantine` | Loads and works |
| Unsigned framework | Fails (arm64 requires a signature; ad-hoc is enough) |

The "returns empty sessions without a valid signature" report in PLAN.md §11 doesn't reproduce: the
signature MediaRemote cares about is perl's, not ours. Our framework only has to pass the loader's
policy check, and ad-hoc passes it unless the file is quarantined.

Test setup: a 25-line Swift CLI played a quiet `say`-generated clip with `AVAudioPlayer` and published
`MPNowPlayingInfoCenter` info (title "Zenith Test Track"). The adapter's own test client
(`MediaRemoteAdapterTestClient`) published metadata without audio and `get` returned `null`, so real
playback is needed for a session to exist. `test` exiting 0 alone doesn't prove much.

## Consequences for M2 / distribution

1. **Strip quarantine from the adapter before spawning perl.** Right-click → Open approves the app,
   but it doesn't remove the quarantine xattr from files nested inside it. The perl process isn't covered by
   the app's Gatekeeper approval, so it gets refused. In the Now Playing provider:
   - On enable, check `getxattr(framework, "com.apple.quarantine")`. If it's set, `removexattr` it.
     Zenith owns its bundle after a drag-install to /Applications, so this needs no privileges.
   - If removal fails (read-only volume, app run from the DMG), copy `MediaRemoteAdapter.framework` +
     `mediaremote-adapter.pl` to `~/Library/Application Support/Zenith/adapter/`, strip quarantine
     there, and verify the copy's code-directory hash matches the bundled one before loading it.
   - The README's `xattr -dr com.apple.quarantine /Applications/Zenith.app` step and the Homebrew cask
     (which strips quarantine) both avoid the issue as well.
   - **Seen for real during M0:** when perl tried to load the quarantined test copy, macOS showed the
     user a Gatekeeper dialog offering **"Move to Bin"**, and the user clicked it. A Zenith user would
     get this exact dialog from a quarantined adapter, and clicking it would delete the adapter from
     inside the app bundle. So quarantine must be stripped **before the first perl spawn, every launch**,
     never as a reaction to a failure. The provider must also survive a missing or trashed adapter: fall
     back to AppleScript, and offer to restore the framework from the copy in Application Support.
2. **Ad-hoc signing is enough. No Developer ID is needed for Now Playing.** The AppleScript fallback
   stays as a safety net in case a future macOS starts checking the loaded library's team ID.
3. **Vendor upstream `ungive/mediaremote-adapter`** (BSD-3) under `Vendor/`, built by our own build
   (no CMake needed: one `clang -dynamiclib` over the 16 `src/` files) and ad-hoc signed with the app.
   The MxIris-LyricsX fork packages the same perl-host mechanism as a Swift package, but it adds a
   third-party dependency (`OpenSoftLinking`) and two long-lived perl processes. We take upstream and
   watch the fork for fixes (it fixed seeking on 26.2).
4. Use `stream --no-artwork --debounce=…` for events, and fetch artwork once per track. That keeps
   with §6.5: no polling.

## Provenance and review

- Upstream `ungive/mediaremote-adapter` @ `9e9dcbe` (2026-11-27). Fork
  `MxIris-LyricsX-Project/mediaremote-adapter` @ `8a25c7c` (2026-09-18).
- Both were cloned into an isolated directory outside the repo and read before anything ran. Upstream:
  the perl script only `dlopen`s the framework and calls one exported symbol. The ObjC sources make no
  network calls, and their only `NSTask` launches the test-client path passed in for `test`. The
  CMake post-build step only ad-hoc signs.
- Nothing from either repo is committed in M0.
