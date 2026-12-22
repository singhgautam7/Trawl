import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channel/api.g.dart';

/// The host APIs as providers, so tests and demo mode can override them.
final downloadsApiProvider = Provider<DownloadsApi>((ref) => DownloadsApi());
final streamsApiProvider = Provider<StreamsApi>((ref) => StreamsApi());
final torrentsApiProvider = Provider<TorrentsApi>((ref) => TorrentsApi());
final queueApiProvider = Provider<QueueApi>((ref) => QueueApi());
final settingsApiProvider = Provider<SettingsApi>((ref) => SettingsApi());
final browserApiProvider = Provider<BrowserApi>((ref) => BrowserApi());
final grabberApiProvider = Provider<GrabberApi>((ref) => GrabberApi());
final backupApiProvider = Provider<BackupApi>((ref) => BackupApi());
final speedApiProvider = Provider<SpeedApi>((ref) => SpeedApi());
final systemApiProvider = Provider<SystemApi>((ref) => SystemApi());
final eventsApiProvider = Provider<TrawlEvents>((ref) => TrawlEvents());
final visibilityApiProvider = Provider<VisibilityApi>((ref) => VisibilityApi());
