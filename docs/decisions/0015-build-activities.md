# ADR 0015 · Gradle and Xcode builds as live activities

Status: accepted (2026-12-01).

## Context

Developers want to look away while a build runs and know when it's done, and how long it has taken so far, without keeping the IDE in front. Zenith must still cost nothing at rest and must never slow down or break a build.

## Decision

Builds from both tools feed one `BuildProvider` (Providers/Builds). A running build is an ambient activity: a hammer, the project name, "Building · <tasks>" (or "Syncing" for an Android Studio sync), and the time so far counting up ("0:42"). It appears once a build has run for 1 s, so an IDE's many tiny Gradle runs never flash. When a build ends, Zenith peeks if it failed, or if it succeeded after at least 5 s (syncs never peek on success). Clicking the card brings the IDE forward. The rules are pure, in `BuildRules` (IslandCore), and tested.

### Xcode: watch DerivedData, no setup

Xcode has no build hooks, but its build database keeps a SQLite rollback journal for the whole build:
- **Start:** `DerivedData/<project>/Build/Intermediates.noindex/XCBuildData/build.db-journal` exists. Measured on a clean build, it is there from about 2 s in until the build ends.
- **End:** the journal goes, and `Logs/Build/LogStoreManifest.plist` gains an entry with the title, start and stop times, and a status (S, W, E).
- **Watching:** `XcodeBuildWatcher` runs a directory-level FSEvents stream on DerivedData (0.3 s latency). It only looks at the two folders above, and ignores `Index.noindex` so index builds don't count.
- **Confirming:** a journal must still exist 1 s after it appears before it counts as a build, so a stray database write isn't one. After the journal goes, the result is awaited for up to 4 s; with no result, the build ends quietly as stopped.
- **Off by default.** Builds with a custom `-derivedDataPath` aren't seen.

### Gradle: an init script, installed on request

`~/.gradle/init.d/zenith-builds.gradle` is a loader:
- **Version check:** it returns at once on Gradle older than 8.1.
- **Never breaks a build:** it applies the real script (`~/Library/Application Support/Zenith/gradle/zenith-flow.gradle`) inside a `try`, so a broken or incompatible script can't fail a build.

The real script is a `Plugin<Gradle>`, and it is safe with the configuration cache:
- **End:** a dataflow action (`FlowScope.always`) reads `FlowProviders.buildWorkResult`. It runs on cache hits and on configuration failures.
- **Start:** sent from `settingsEvaluated` when the cache misses. On a cache hit no script runs (measured), so a shared build service registered with `onTaskCompletion` sends the start when the first task finishes. In a real Android build that is within milliseconds.
- **Transport:** one line of JSON per event to the Activity API socket, using `java.net.UnixDomainSocketAddress` looked up by reflection, so a JDK older than 16 just skips it.
- **Tested:** on Gradle 9.1 and 9.6, with and without the configuration cache, and with task and configuration failures.

### Activity API fix

Sockets accepted from the non-blocking listener inherited `O_NONBLOCK`. A client that connects and then writes a moment later (the JVM does) was read as empty and hung up on ("Broken pipe"). Accepted sockets are now blocking, bounded by the existing 2 s receive timeout.

## Cost

Nothing at rest: the FSEvents stream is idle and the Gradle script runs only inside Gradle. While a build runs, there is one wakeup a second for the label, plus a few coalesced FSEvents for Xcode.
