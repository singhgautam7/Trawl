/// Every error and note from the study's catalogue (specs 05), with its exact words.
/// Notifications use the same words from ErrorWords.kt; a test compares the two.
library;

import '../channel/api.g.dart';
import '../format/format.dart';

/// Every fix button in the catalogue. [fix] is the contract action when one exists;
/// the rest are handled by the screen (open a page, pick a folder, copy, dismiss).
enum FixButton {
  openNetworkSettings('Open network settings'),
  pause('Pause'),
  useMobileDataOnce('Use mobile data this time', FixAction.useMobileDataOnce),
  settings('Settings'),
  retryNow('Retry now', FixAction.retry),
  openLinkInBrowser('Open link in browser'),
  editLink('Edit link'),
  retry('Retry', FixAction.retry),
  copyLink('Copy link'),
  allowCertOnce('Download anyway (this file only)', FixAction.allowCertOnce),
  remove('Remove'),
  proceed('Continue'),
  alwaysAllow('Always allow'),
  cancel('Cancel'),
  downloadNow('Download now', FixAction.useMobileDataOnce),
  waitForWifi('Wait for Wi-Fi'),
  changeLimit('Change limit'),
  signIn('Sign in'),
  signInInBrowser('Open in browser to sign in'),
  addCookie('Add cookie/header'),
  proxySettings('Proxy settings'),
  refreshLink('Refresh link'),
  openInBrowser('Open in browser'),
  startAgain('Start again', FixAction.startOver),
  keepWhatIHave('Keep what I have', FixAction.keepPartial),
  useOneConnection('Use 1 connection', FixAction.useOneConnection),
  copyDetails('Copy details'),
  startOver('Start over', FixAction.startOver),
  keepWaiting('Keep waiting', FixAction.keepWaiting),
  retryOneConnection('Retry with 1 connection', FixAction.useOneConnection),
  keepOldSaveNew('Keep old copy and save new as a new file', FixAction.keepOldSaveNew),
  saveWebPage('Save the page anyway', FixAction.saveWebPage),
  rename('Rename'),
  openAs('Open as {type2}'),
  edit('Edit'),
  pasteAgain('Paste again'),
  keepBoth('Keep both'),
  replace('Replace'),
  openExisting('Open existing'),
  freeUpSpace('Free up space'),
  changeFolder('Change folder'),
  resume('Resume'),
  chooseFolder('Choose folder'),
  useDefaultFolder('Use default folder'),
  chooseAnotherFolder('Choose another folder'),
  tryAgain('Try again', FixAction.retry),
  turnOnNotifications('Turn on notifications'),
  notNow('Not now'),
  resumeAll('Resume all'),
  fixBackground('Fix background downloading'),
  openTrawl('Open Trawl'),
  restoreBackup('Restore backup'),
  okGotIt('OK, got it'),
  resumeAnyway('Resume anyway', FixAction.resumeAnyway),
  retryMissingPieces('Retry missing pieces', FixAction.retryMissingPieces),
  mergeWhatWeHave('Merge what we have', FixAction.mergeWhatWeHave),
  stop('Stop'),
  saveAsTs('Save as .ts', FixAction.saveAsTs),
  saveSeparately('Save video and audio separately', FixAction.saveTracksSeparately),
  downloadAgain('Download again', FixAction.downloadAgain),
  keepFileAnyway('Keep file anyway', FixAction.keepFileAnyway),
  fixField('Fix'),
  addTrackers('Add trackers'),
  chooseAnotherFile('Choose another file');

  const FixButton(this.label, [this.fix]);
  final String label;
  final FixAction? fix;
}

class ErrorDef {
  const ErrorDef(this.id, this.title, this.template, this.buttons, {this.variants = const {}});

  /// `E-05`, `E-16a` and so on.
  final String id;

  /// Short heading for the Fix sheet.
  final String title;

  /// The words with their `{blanks}`, for [fillMessage]. Empty when the catalogue says the case is silent.
  final String template;

  /// The words when there is nothing to fill the blanks with.
  String get message => template.split(_sentenceEnd).every(_blank.hasMatch) ? title : fillMessage(template);
  final List<FixButton> buttons;

  /// Other wordings of the same error: giveUp, gone, roaming, limit, fallback, alarm, scheme.
  final Map<String, String> variants;
}

/// For an id the table doesn't know, or an internal fault.
const internalError = ErrorDef('internal', 'Something went wrong', 'Something went wrong inside Trawl', [
  FixButton.copyDetails,
]);

const errorTable = <ErrorDef>[
  ErrorDef('E-01', 'No internet', 'No internet. Trawl will carry on when you are back online.', [
    FixButton.openNetworkSettings,
    FixButton.pause,
  ]),
  ErrorDef('E-02', 'Waiting for Wi-Fi', 'Waiting for Wi-Fi.', [FixButton.useMobileDataOnce, FixButton.settings]),
  ErrorDef(
    'E-16a',
    'Site not answering',
    'The site is not answering. Trying again.',
    [FixButton.retryNow, FixButton.openLinkInBrowser],
    variants: {'giveUp': 'The site did not answer after several tries.'},
  ),
  ErrorDef('E-16b', 'Download stalled', 'Download stalled. Trawl is reconnecting.', [FixButton.retryNow]),
  ErrorDef('E-21', 'Site not found', 'Can\'t find this website. Check the link, or your internet.', [
    FixButton.editLink,
    FixButton.retry,
    FixButton.copyLink,
  ]),
  ErrorDef('E-22', 'Connection lost', 'Connection lost. Trawl will try again.', [
    FixButton.retryNow,
    FixButton.openLinkInBrowser,
  ]),
  ErrorDef(
    'E-23',
    'Certificate not trusted',
    'This site\'s security certificate can\'t be trusted, so Trawl stopped.',
    [FixButton.allowCertOnce, FixButton.openLinkInBrowser, FixButton.remove],
  ),
  ErrorDef('E-17a', 'Link goes in circles', 'This link keeps sending Trawl in circles.', [
    FixButton.openLinkInBrowser,
    FixButton.editLink,
    FixButton.remove,
  ]),
  ErrorDef('E-17b', 'Less secure link', 'This link moves from a secure to a non-secure connection. Continue?', [
    FixButton.proceed,
    FixButton.alwaysAllow,
    FixButton.cancel,
  ]),
  ErrorDef(
    'E-47',
    'Mobile data',
    'This file is {size}. Download it on mobile data?',
    [FixButton.downloadNow, FixButton.waitForWifi, FixButton.changeLimit],
    variants: {
      'roaming': 'Waiting. Mobile data is blocked while roaming.',
      'limit': 'Daily data limit reached. Resumes tomorrow.',
    },
  ),
  ErrorDef('E-08', 'Sign-in needed', 'This file needs a sign-in.', [
    FixButton.signIn,
    FixButton.signInInBrowser,
    FixButton.addCookie,
  ]),
  ErrorDef('E-24', 'Proxy sign-in needed', 'Your proxy needs a user name and password.', [FixButton.proxySettings]),
  ErrorDef(
    'E-05',
    'Link expired',
    'This link has expired or isn\'t allowed any more.',
    [FixButton.refreshLink, FixButton.openInBrowser, FixButton.retry],
    variants: {'gone': 'This link has expired.'},
  ),
  ErrorDef('E-25', 'File not found', 'The server says this file isn\'t there any more.', [
    FixButton.editLink,
    FixButton.openLinkInBrowser,
    FixButton.retry,
    FixButton.remove,
  ]),
  ErrorDef('E-26', 'File changed', 'The file on the server changed, so Trawl needs to start again.', [
    FixButton.startAgain,
    FixButton.keepWhatIHave,
  ]),
  ErrorDef(
    'E-10',
    'Few connections allowed',
    'The site allows few connections. Using {n} at a time.',
    [FixButton.retryNow, FixButton.useOneConnection],
    variants: {'giveUp': 'The site is busy. Trawl will try again later.'},
  ),
  ErrorDef(
    'E-27',
    'Server problem',
    'The server has a problem. Trawl will try again.',
    [FixButton.retryNow, FixButton.openLinkInBrowser],
    variants: {'giveUp': 'The server kept failing. Try again later.'},
  ),
  ErrorDef('E-28', 'Unusable answer', 'The server answered in a way Trawl can\'t use (code {code}).', [
    FixButton.openLinkInBrowser,
    FixButton.copyDetails,
    FixButton.remove,
  ]),
  ErrorDef(
    'E-07',
    'Cannot continue',
    'This site can\'t continue a download where it stopped. Starting over means downloading everything again.',
    [FixButton.startOver, FixButton.keepWaiting, FixButton.remove],
  ),
  ErrorDef('E-29', 'Size unknown', '{n} MB so far', []),
  ErrorDef(
    'E-30',
    'Wrong part received',
    'The server sent the wrong part of the file. Trawl stopped to avoid damaging it.',
    [FixButton.retryOneConnection, FixButton.startOver],
  ),
  ErrorDef('E-31', 'Ending early', 'The download keeps ending early.', [FixButton.retryNow]),
  ErrorDef(
    'E-06',
    'File changed',
    'The file on the server has changed since you started. The parts you have no longer match.',
    [FixButton.startOver, FixButton.keepOldSaveNew, FixButton.cancel],
  ),
  ErrorDef('E-09', 'Not a file', 'This link opens a web page, not a file.', [
    FixButton.openInBrowser,
    FixButton.saveWebPage,
    FixButton.remove,
  ]),
  ErrorDef('E-32', 'Different file type', 'Saved as {name}. The site said {type}, the contents look like {type2}.', [
    FixButton.rename,
    FixButton.openAs,
  ]),
  ErrorDef('E-33', 'Compressed file', '', []),
  ErrorDef(
    'E-35',
    'Not a web link',
    'That doesn\'t look like a web link.',
    [FixButton.edit, FixButton.pasteAgain],
    variants: {'scheme': 'Trawl can\'t download {scheme} links.'},
  ),
  ErrorDef('E-36', 'Name cleaned up', 'Saved as {clean name}.', [FixButton.rename]),
  ErrorDef('E-37', 'Name shortened', 'The long name was shortened.', [FixButton.rename]),
  ErrorDef('E-38', 'Name chosen', 'The site gave no name, so Trawl used {name}.', [FixButton.rename]),
  ErrorDef('E-18', 'Name already used', 'A file called {name} is already here.', [
    FixButton.keepBoth,
    FixButton.replace,
    FixButton.openExisting,
    FixButton.cancel,
  ]),
  ErrorDef('E-03', 'Not enough space', 'Not enough space. This download needs {size}, and {free} is free.', [
    FixButton.freeUpSpace,
    FixButton.changeFolder,
    FixButton.resume,
  ]),
  ErrorDef('E-04', 'File too big', 'This storage can\'t hold files over 4 GB. Choose another folder.', [
    FixButton.changeFolder,
    FixButton.cancel,
  ]),
  ErrorDef('E-14', 'Cannot write to folder', 'Trawl can\'t write to your download folder any more.', [
    FixButton.chooseFolder,
    FixButton.useDefaultFolder,
    FixButton.pause,
  ]),
  ErrorDef('E-39', 'SD card missing', 'The SD card isn\'t there. Put it back to carry on.', [
    FixButton.chooseAnotherFolder,
    FixButton.resume,
  ]),
  ErrorDef('E-40', 'Partial file deleted', 'The partly downloaded file was deleted.', [
    FixButton.startOver,
    FixButton.remove,
  ]),
  ErrorDef(
    'E-41',
    'One connection only',
    'This folder can\'t take a download in pieces. Trawl is using one connection.',
    [FixButton.changeFolder],
  ),
  ErrorDef('E-42', 'Cannot create file', 'Trawl can\'t create the file in this folder.', [
    FixButton.chooseFolder,
    FixButton.rename,
    FixButton.useDefaultFolder,
  ]),
  ErrorDef('E-60', 'Write failed', 'Trawl couldn\'t write to this file.', [FixButton.tryAgain, FixButton.changeFolder]),
  ErrorDef('E-43', 'Partial file lost', 'The partly downloaded file was lost. Starting again.', [FixButton.startOver]),
  ErrorDef(
    'E-19',
    'Notifications off',
    'Notifications are off, so you won\'t see progress. Downloads still work.',
    [FixButton.turnOnNotifications, FixButton.notNow],
    variants: {'alarm': 'Exact start time isn\'t allowed. Trawl will start within about 10 minutes of the set time.'},
  ),
  ErrorDef('E-20', 'Trawl was stopped', 'Trawl was stopped. Tap to carry on.', [FixButton.resumeAll]),
  ErrorDef('E-44', 'Phone stops Trawl', 'Your phone is stopping Trawl in the background.', [
    FixButton.fixBackground,
    FixButton.notNow,
  ]),
  ErrorDef('E-45', 'Paused by Android', 'Android pauses long background downloads. Open Trawl to continue.', [
    FixButton.proceed,
  ]),
  ErrorDef('E-46', 'Could not start', 'Trawl couldn\'t start in the background. Open it to carry on.', [
    FixButton.openTrawl,
  ]),
  ErrorDef('E-61', 'List was reset', 'Trawl\'s list was reset. Your files are safe.', [
    FixButton.restoreBackup,
    FixButton.okGotIt,
  ]),
  ErrorDef('E-48', 'Paused for battery', 'Paused to save battery. Resumes when you charge.', [FixButton.resumeAnyway]),
  ErrorDef('E-11', 'Copy-protected', 'This video is copy-protected, so Trawl can\'t download it.', [
    FixButton.remove,
    FixButton.openInBrowser,
  ]),
  ErrorDef('E-50', 'No key for this video', 'Trawl couldn\'t get the key to unlock this video.', [
    FixButton.refreshLink,
    FixButton.signIn,
    FixButton.openInBrowser,
  ]),
  ErrorDef('E-12', 'Missing piece', 'Part {n} of this video is missing on the server.', [
    FixButton.retryMissingPieces,
    FixButton.mergeWhatWeHave,
    FixButton.stop,
  ]),
  ErrorDef(
    'E-13',
    'Could not join pieces',
    'Trawl couldn\'t join the video pieces. The pieces are kept.',
    [FixButton.tryAgain, FixButton.saveAsTs, FixButton.freeUpSpace],
    variants: {'fallback': 'Saved as a .ts file because converting to MP4 failed.'},
  ),
  ErrorDef('E-51', 'Cannot make an MP4', 'This video\'s format can\'t go into an MP4.', [
    FixButton.saveSeparately,
    FixButton.saveAsTs,
    FixButton.cancel,
  ]),
  ErrorDef('E-52', 'Live stream', 'This is a live stream. Trawl can\'t save live streams yet.', [FixButton.remove]),
  ErrorDef('E-53', 'Playlist unreadable', 'Trawl can\'t read this video\'s playlist.', [
    FixButton.openInBrowser,
    FixButton.copyLink,
  ]),
  ErrorDef('E-15', 'Checksum does not match', 'The file doesn\'t match its checksum. It may be damaged.', [
    FixButton.downloadAgain,
    FixButton.keepFileAnyway,
    FixButton.remove,
  ]),
  ErrorDef('E-54', 'Wrong checksum length', 'That checksum isn\'t the right length.', [FixButton.fixField]),
  ErrorDef('E-59', 'Invalid header', 'This header isn\'t valid.', [FixButton.fixField]),
  ErrorDef('E-55', 'Torrent not found', 'Trawl couldn\'t find this torrent\'s details. It may be dead.', [
    FixButton.tryAgain,
    FixButton.addTrackers,
    FixButton.remove,
  ]),
  ErrorDef('E-56', 'Nobody sharing', 'Nobody is sharing this right now. Trawl will keep looking.', [
    FixButton.pause,
    FixButton.addTrackers,
  ]),
  ErrorDef('E-57', 'Using Trawl space', 'Downloading in Trawl\'s own space, then moving to your folder when done.', [
    FixButton.changeFolder,
  ]),
  ErrorDef('E-58', 'Invalid torrent', 'That torrent file or magnet link isn\'t valid.', [FixButton.chooseAnotherFile]),
  ErrorDef('E-62', 'Newer backup', 'Update Trawl to restore this file.', []),
  ErrorDef('E-63', 'Wrong password', 'That password is not right.', []),
  ErrorDef('E-64', 'Not a backup', 'This file isn\'t a Trawl backup, or it is damaged.', []),
  ErrorDef('E-65', 'No links', 'There are no links in that file.', []),
  ErrorDef('E-66', 'Not allowed by the site', 'This site asks apps not to read that page.', []),
  ErrorDef('E-67', 'Not a web page', 'That address is not a web page.', []),
];

final _byId = {for (final e in errorTable) e.id: e};

/// The entry for [id], or [internalError].
ErrorDef errorFor(String? id) => _byId[id] ?? internalError;

const _byteKeys = {'size', 'free'};

final _blank = RegExp(r'\{([^}]+)\}');
final _sentenceEnd = RegExp(r'(?<=[.?!]) ');

/// Fills `{placeholders}`. Values for size and free arrive as bytes and are formatted.
/// A sentence with a placeholder that has no value is left out, so a raw one is never shown.
String fillMessage(String template, [Map<String, String>? args]) {
  final known = template
      .split(_sentenceEnd)
      .where((s) => _blank.allMatches(s).every((m) => args?[m[1]] != null))
      .join(' ');
  if (known.isEmpty && template.isNotEmpty) return internalError.title;
  return known.replaceAllMapped(_blank, (m) {
    final v = args![m[1]]!;
    final n = _byteKeys.contains(m[1]) ? int.tryParse(v) : null;
    return n == null ? v : formatBytes(n);
  });
}

