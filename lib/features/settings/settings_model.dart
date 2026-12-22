import 'package:flutter/material.dart';

import '../../app/routes.dart';
import '../../core/settings/setting_def.dart';

/// Page metadata the catalogue has no room for: order, icons and the line under
/// a link. The rows themselves always come from assets/settings.json.
class PageInfo {
  const PageInfo(this.icon, this.line);
  final IconData icon;
  final String line;
}

/// The index, in board order. Keys are page names from the catalogue.
const settingsIndex = <String, Map<String, PageInfo>>{
  'Downloading': {
    'Downloads': PageInfo(Icons.download_rounded, 'Parts, limits, retries'),
    'Folders': PageInfo(Icons.folder_rounded, 'Where files go'),
    'Network': PageInfo(Icons.wifi_rounded, 'Mobile data, proxy, DNS'),
    'Queue and schedule': PageInfo(Icons.schedule_rounded, 'Night window, battery'),
    'Notifications': PageInfo(Icons.notifications_rounded, 'Progress, lock screen'),
  },
  'Web': {
    'Browser': PageInfo(Icons.language_rounded, 'Search, tabs, privacy'),
    'Ad blocking': PageInfo(Icons.shield_rounded, 'Lists and your rules'),
    'Torrents': PageInfo(Icons.hub_rounded, 'Sharing and trackers'),
    'Link capture': PageInfo(Icons.link_rounded, 'Copied links, other apps'),
  },
  'App': {
    'Appearance': PageInfo(Icons.palette_rounded, 'Theme, colour, lists'),
    'Backup': PageInfo(Icons.cloud_download_rounded, 'Save and restore everything'),
    'Advanced': PageInfo(Icons.build_rounded, 'Log, reset'),
    'About': PageInfo(Icons.info_rounded, 'Version, licences, help'),
  },
};

/// Inner pages in board order, under their parent.
const subPages = <String, Map<String, PageInfo>>{
  'Downloads': {
    'After a download': PageInfo(Icons.task_alt_rounded, 'Changed files, clean up'),
    'Streams': PageInfo(Icons.smart_display_rounded, 'Quality, audio, subtitles'),
    'Retries': PageInfo(Icons.replay_rounded, 'How often, how long'),
    'Advanced': PageInfo(Icons.tune_rounded, 'Parts and pieces'),
  },
  'Folders': {'After a download': PageInfo(Icons.task_alt_rounded, 'Move, gallery, delete')},
  'Network': {
    'Proxy': PageInfo(Icons.swap_horiz_rounded, ''),
    'DNS': PageInfo(Icons.dns_rounded, ''),
    'Advanced': PageInfo(Icons.tune_rounded, 'Timeouts and identity'),
  },
  'Queue and schedule': {
    'Schedule': PageInfo(Icons.event_rounded, ''),
    'Battery and background': PageInfo(Icons.battery_5_bar_rounded, 'When to pause'),
    'Advanced': PageInfo(Icons.tune_rounded, 'Connections, keep awake'),
  },
  'Notifications': {'Floating window': PageInfo(Icons.picture_in_picture_rounded, '')},
  'Browser': {
    'Finding files': PageInfo(Icons.manage_search_rounded, 'What Trawl looks for'),
    'Search and start': PageInfo(Icons.search_rounded, 'Search engine, start page'),
    'Tabs': PageInfo(Icons.tab_rounded, 'Restore, open, address bar'),
    'Pages and video': PageInfo(Icons.article_rounded, 'Text size, dark pages'),
    'Privacy': PageInfo(Icons.lock_rounded, 'Cookies and clearing'),
    'Sites': PageInfo(Icons.public_rounded, 'What sites can ask for'),
    'Bookmarks': PageInfo(Icons.bookmark_rounded, 'Import, export, order'),
    'Advanced': PageInfo(Icons.tune_rounded, 'JavaScript, headers'),
  },
  'Torrents': {
    'Sharing': PageInfo(Icons.share_rounded, 'After a download ends'),
    'Trackers': PageInfo(Icons.hub_rounded, 'Lists and extras'),
    'Advanced': PageInfo(Icons.tune_rounded, 'Port, peers, encryption'),
  },
  'Appearance': {
    'Theme': PageInfo(Icons.palette_rounded, ''),
    'Header': PageInfo(Icons.web_asset_rounded, ''),
    'Downloads list': PageInfo(Icons.view_list_rounded, 'Rows, order and tabs'),
  },
};

/// Pages built by hand, under the same route as the rest.
abstract final class SpecialPages {
  static const typeFolders = 'Folders › Folder for each type';
  static const fileTypes = 'Folders › Edit file types';
  static const storage = 'Folders › Storage and cache';
  static const blockLists = 'Ad blocking › Block lists';
  static const myRules = 'Ad blocking › My rules';
  static const theme = 'Appearance › Theme';
}

/// In the catalogue but with nothing behind them in Trawl yet, so not shown: no intent
/// checks a token, there are no tips to bring back, and nothing picks a block list file.
const notShown = {
  'au.intents', 'au.intentToken', 'pv.resetTips', 'tr.ipFilterFile', //
  'ui.language', 'ui.icon', // one choice each, so nothing to choose
};

/// Where the boards order rows differently from the catalogue (HANDOFF section 7).
const _order = [
  'dl.maxConcurrent', 'dl.parts', 'dl.speedLimit', 'dl.verifyChecksum', //
  'fs.lowSpace', 'fs.storageInfo', 'fs.tempLocation',
  'net.proxy.enabled', 'net.proxy.type',
  'tr.sequential', 'tr.showPeers',
];

/// The route name of the page a row is on: "Downloads › Advanced".
String pageOf(SettingDef d) => d.pagePath.join(' › ');

/// The page's groups in order, each with its rows.
Map<String, List<SettingDef>> groupsOn(SettingsCatalog cat, String page) {
  final out = <String, List<SettingDef>>{};
  for (final d in cat.defs) {
    if (pageOf(d) == page && !notShown.contains(d.key)) (out[d.group] ??= []).add(d);
  }
  for (final rows in out.values) {
    // A stable reorder of the named keys among themselves.
    final named = [for (final k in _order) ...rows.where((d) => d.key == k)];
    var i = 0;
    for (var j = 0; j < rows.length; j++) {
      if (_order.contains(rows[j].key)) rows[j] = named[i++];
    }
  }
  if (page == 'Notifications') {
    final sound = out.remove('Privacy and sound');
    if (sound != null) out['Privacy and sound'] = sound;
  }
  return out;
}

/// Search hits as the board lists them: matches in the label first, then the
/// index's page order.
List<SettingDef> searchHits(SettingsCatalog cat, String query) {
  final pages = [for (final group in settingsIndex.values) ...group.keys];
  final words = query.toLowerCase().split(RegExp(r'\s+'));
  final hits = [for (final d in cat.search(query)) if (!notShown.contains(d.key)) d];
  int rank(SettingDef d) =>
      (words.every(d.label.toLowerCase().contains) ? 0 : pages.length) + pages.indexOf(d.pagePath.first);
  final order = [for (var i = 0; i < hits.length; i++) i]
    ..sort((a, b) {
      final c = rank(hits[a]).compareTo(rank(hits[b]));
      return c != 0 ? c : a.compareTo(b);
    });
  return [for (final i in order) hits[i]];
}

/// Where a search hit goes: the row's page, with the row marked.
String routeTo(SettingDef d) => Routes.settingsPage(pageOf(d), highlight: d.key);

/// Lines the boards show for rows the catalogue gives none.
const boardLines = <String, String>{
  'dl.maxConcurrent': 'How many run at the same time',
  'dl.parts': 'Pieces each file is fetched in',
  'st.parallel': 'Pieces fetched together',
  'br.newTabs': 'In front, behind, or ask',
  'br.textSize': 'Text size on web pages',
  'au.clip.persistent': 'Tap it to add a copied link',
  'bg.batteryStop': 'Not while charging',
  'ov.info': 'What the window shows',
  'ov.opacity': 'How see-through it is',
};

/// A row that only works while another setting allows it: the other key and the test.
final dependsOn = <String, (String, bool Function(Object?))>{
  'dl.autoStart': ('dl.skipEditor', _on),
  'dl.cleanupFailed': ('dl.cleanupDays', (v) => v != 0),
  for (final k in ['perPart', 'baseDelay', 'maxDelay', 'jobAttempts', 'giveUpAfter', 'waitForNetwork', 'hardErrors'])
    'dl.retry.$k': ('dl.retry.enabled', _on),
  'fs.typeFolder.*': ('fs.useTypeFolders', _on),
  'fs.moveOnFinish.target': ('fs.moveOnFinish.enabled', _on),
  'fs.moveOnFinish.torrents': ('fs.moveOnFinish.enabled', _on),
  'net.dataLimit.amount': ('net.dataLimit.enabled', _on),
  'net.dataLimit.scope': ('net.dataLimit.enabled', _on),
  'net.userAgentCustom': ('net.userAgent', _custom),
  'net.dns.customUrl': ('net.dns.mode', _custom),
  for (final k in ['type', 'host', 'port', 'user', 'password']) 'net.proxy.$k': ('net.proxy.enabled', _on),
  for (final k in ['combine', 'info', 'size', 'opacity']) 'ov.$k': ('ov.enabled', _on),
  'br.homepageUrl': ('br.homepage', _custom),
  'br.searchCustom': ('br.searchEngine', _custom),
  'br.userAgentCustom': ('br.userAgent', _custom),
  'au.clip.allUrls': ('au.clip.enabled', _on),
  'au.clip.exclude': ('au.clip.enabled', _on),
  'ad.cosmetic': ('ad.filterLists', _on),
  for (final k in ['seedRatio', 'seedMinutes', 'seedWifiOnly', 'seedCharging', 'maxActiveSeeds'])
    'tr.$k': ('tr.seed', _on),
  'ui.black': ('ui.theme', (v) => v != 'light'),
};

bool _on(Object? v) => v == true;
bool _custom(Object? v) => v == 'custom';
