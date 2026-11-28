// Platform — Private API shims: dlopen + symbol checks + kill switches.
//
// Stub for M0. Real implementation lands in M2 (see PLAN.md §12).

/// Namespace marker so the module links; replaced as the module gains real types.
public enum PlatformModule {
    public static let milestone = "M2"
}
