# SmartSplitVPN 5.9.16 candidate — SmartSuite 1.0

Six approved palettes, Arctic Steel default with system light/dark. Desktop home uses the existing connection, profile, rule and diagnosis handlers in three selectable views (not separate processes/windows). Rule list displays actual configured rule data; enabled is not proof of a live route. No change to core or route storage. Appearance is separate from VPN configuration.

Local individual override persists in existing app SharedPreferences. Proposed read-only family input: WorkspaceAI/appearance.json under LOCALAPPDATA, schemaVersion 1, global family (arctic, graphite, carbon, atelier), mode (light, dark, system; system/dark only for arctic and graphite). Last valid family value cached locally. WORKSPACE writer integration is not in this candidate. No new service or synchronization transport. Candidate is not production accepted until native regression, setup/rollback and visual acceptance.
