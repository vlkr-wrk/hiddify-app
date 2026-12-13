import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/connection/model/startup_connection.dart';

void main() {
  group("shouldRestoreConnectionOnStartup", () {
    test("restores on desktop when the user had it running and a profile is active", () {
      expect(shouldRestoreConnectionOnStartup(isDesktop: true, startedByUser: true, hasActiveProfile: true), isTrue);
    });

    test("does not restore when the user never started it", () {
      expect(shouldRestoreConnectionOnStartup(isDesktop: true, startedByUser: false, hasActiveProfile: true), isFalse);
    });

    test("does not restore without an active profile", () {
      expect(shouldRestoreConnectionOnStartup(isDesktop: true, startedByUser: true, hasActiveProfile: false), isFalse);
    });

    test("does not restore on mobile", () {
      expect(shouldRestoreConnectionOnStartup(isDesktop: false, startedByUser: true, hasActiveProfile: true), isFalse);
    });

    test("does not restart a tunnel already restored by the platform", () {
      expect(
        shouldRestoreConnectionOnStartup(
          isDesktop: true,
          startedByUser: true,
          hasActiveProfile: true,
          isAlreadyRunning: true,
        ),
        isFalse,
      );
    });
  });

  group("SmartSplitVPN recovery", () {
    bool allowed({bool intent = true, bool profile = true, bool stopped = true, bool idle = true, bool busy = false}) =>
        smartRecoveryAllowed(startedByUser: intent, hasActiveProfile: profile, coreStopped: stopped, uiDisconnected: idle, busy: busy);

    test("restores only a known stopped tunnel with existing user intent", () {
      expect(allowed(), isTrue);
      expect(allowed(intent: false), isFalse);
      expect(allowed(profile: false), isFalse);
      expect(allowed(stopped: false), isFalse);
      expect(allowed(idle: false), isFalse);
      expect(allowed(busy: true), isFalse);
    });
    test("trial requires exact accepted release", () {
      expect(smartTrialAccepted({'schemaVersion': 1, 'phase': 'Accepted', 'current': '5.9.18+50918'}, '5.9.18+50918'), isTrue);
      expect(smartTrialAccepted({'schemaVersion': 1, 'phase': 'Trial', 'current': '5.9.18+50918'}, '5.9.18+50918'), isFalse);
      expect(smartTrialAccepted({'schemaVersion': 1, 'phase': 'Accepted', 'current': '5.9.17+50917'}, '5.9.18+50918'), isFalse);
      expect(smartTrialAccepted(null, '5.9.18+50918'), isFalse);
    });
  });

  group("managed silent startup", () {
    bool silent({bool smart = true, bool preference = false, bool auto = false, bool trial = false}) =>
      smartSilentStart(isSmartSplit: smart, userPreference: preference, autoStart: auto, trial: trial);

    test("login stays in tray but a trial is visible for health verification", () {
      expect(silent(auto: true), isTrue);
      expect(silent(auto: true, trial: true), isFalse);
      expect(silent(preference: true, trial: true), isFalse);
      expect(silent(), isFalse);
      expect(silent(preference: true), isTrue);
      expect(silent(smart: false, auto: true), isFalse);
      expect(silent(smart: false, preference: true, trial: true), isTrue);
    });
  });

  group("startup connect retries", () {
    test("tries at least three times", () {
      expect(startupConnectAttempts, greaterThanOrEqualTo(3));
    });

    test("the first attempt is immediate and later ones wait longer", () {
      expect(startupConnectRetryDelay(1), Duration.zero);
      for (var attempt = 2; attempt <= startupConnectAttempts; attempt++) {
        expect(startupConnectRetryDelay(attempt), greaterThan(startupConnectRetryDelay(attempt - 1)));
      }
    });
  });
}
