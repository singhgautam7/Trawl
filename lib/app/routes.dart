/// Every path in the app. Screens navigate with these only.
/// An id goes in the path; anything larger goes in `extra`.
abstract final class Routes {
  // Tabs
  static const home = '/';
  static const downloads = '/downloads';
  static const more = '/more';

  // First run, downloads, add, queue
  static const welcome = '/welcome';
  static const setup = '/setup';
  static const detailsPattern = '/download/:id';
  static String details(int id) => '/download/$id';

  /// extra: `ProbeInfo` or `AddSpec`, see the add feature.
  static const editor = '/add/editor';
  static const addMany = '/add/many';
  static const queue = '/queue';
  static const permissions = '/permissions';
  static const batteryHelp = '/permissions/battery';

  // Browser and grabber. extra on browser: an address or search words.
  static const browser = '/browser';
  static const bookmarks = '/browser/bookmarks';
  static const history = '/browser/history';
  static const siteRules = '/browser/sites';
  static const grabber = '/grabber';

  // More
  static const settings = '/settings';
  static const settingsPagePattern = '/settings/page/:page';

  /// [highlight] is a settings key to scroll to and mark.
  static String settingsPage(String page, {String? highlight}) => Uri(
        path: '/settings/page/${Uri.encodeComponent(page)}',
        queryParameters: highlight == null ? null : {'key': highlight},
      ).toString();
  static const settingsSearch = '/settings/search';
  static const backup = '/backup';
  static const analytics = '/analytics';
  static const speedTest = '/speed-test';
  static const howTo = '/how-to';
  static const about = '/about';
  static const licences = '/about/licences';
}
