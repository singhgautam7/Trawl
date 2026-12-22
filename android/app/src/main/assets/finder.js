// Tells Trawl which media and file links a page holds. It only reads the page, and can only send text.
(function () {
  var port = window.trawlFound;
  if (!port || window.__trawlFinder) return;
  window.__trawlFinder = true;
  var FILE = /\.(mp4|m4v|webm|mkv|mov|avi|flv|mp3|m4a|aac|ogg|opus|flac|wav|m3u8|mpd|zip|rar|7z|gz|xz|iso|apk|exe|msi|dmg|deb|pdf|epub|docx?|xlsx?|pptx?|torrent|srt|vtt)([?#]|$)/i;
  var seen = new Set();
  var timer = 0;

  function scan() {
    timer = 0;
    var out = [];
    function add(url, type) {
      if (!url || url.length > 4096 || url.indexOf('http') !== 0 || seen.has(url) || seen.size >= 1000 || out.length >= 100) return;
      seen.add(url);
      out.push({ u: url, t: type });
    }
    document.querySelectorAll('video, audio').forEach(function (m) {
      var type = m.tagName === 'AUDIO' ? 'audio' : 'video';
      add(m.currentSrc || m.src, type);
      m.querySelectorAll('source').forEach(function (s) { add(s.src, type); });
    });
    document.querySelectorAll('a[href]').forEach(function (a) {
      if (typeof a.href === 'string' && FILE.test(a.href)) add(a.href, 'link');
    });
    if (out.length) port.postMessage(JSON.stringify(out));
  }

  function later() {
    if (!timer) timer = setTimeout(scan, 800);
  }

  new MutationObserver(later).observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['src', 'href'] });
  document.addEventListener('DOMContentLoaded', later);
  document.addEventListener('loadedmetadata', later, true);
  document.addEventListener('play', later, true);
  document.addEventListener('encrypted', function () { port.postMessage('[{"t":"encrypted"}]'); }, true);
  later();
})();
