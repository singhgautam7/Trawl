/// Features that could one day be gated. Nothing is: no billing, no Pro locks (decisions D4).
enum Feature { siteGrabber, speedTest, adBlocking, backup, scheduler }

class Entitlements {
  const Entitlements._();

  static bool isEnabled(Feature f) => true;
}
