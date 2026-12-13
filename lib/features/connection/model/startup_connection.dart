/// Decides whether the tunnel should be brought back up when the desktop app starts.
///
/// Only desktop restores the previous session: mobile relies on the platform VPN
/// service and the quick-settings tile, which bring their own lifecycle.
bool shouldRestoreConnectionOnStartup({
  required bool isDesktop,
  required bool startedByUser,
  required bool hasActiveProfile,
  bool isAlreadyRunning = false,
}) => isDesktop && startedByUser && hasActiveProfile && !isAlreadyRunning;

/// How many times the desktop app tries to restore the tunnel on startup. Right after a
/// login autostart the network, the service or the core is often not ready yet, and one
/// failed try left the user disconnected with an error (#2482).
const startupConnectAttempts = 3;

/// The wait before startup attempt [attempt] (1-based); it grows so a slow network
/// or service has time to come up.
Duration startupConnectRetryDelay(int attempt) => Duration(seconds: 3 * (attempt - 1));


/// A SmartSplitVPN recovery may only start a stopped tunnel. Unknown or
/// transitional status is not evidence that another tunnel can be started.
bool smartRecoveryAllowed({
  required bool startedByUser,
  required bool hasActiveProfile,
  required bool coreStopped,
  required bool uiDisconnected,
  required bool busy,
}) => startedByUser && hasActiveProfile && coreStopped && uiDisconnected && !busy;

/// A managed trial stays disconnected until the local manager confirms startup.
/// Only the exact accepted version is eligible to restore existing user intent.
bool smartTrialAccepted(Object? state, String exactVersion) =>
    state is Map &&
    state['schemaVersion'] == 1 &&
    state['phase'] == 'Accepted' &&
    state['current'] == exactVersion;

/// Managed login normally stays in the tray. A trial must expose its native
/// window for the existing manager's startup health check.
bool smartSilentStart({
  required bool isSmartSplit,
  required bool userPreference,
  required bool autoStart,
  required bool trial,
}) => isSmartSplit ? !trial && (autoStart || userPreference) : userPreference;
