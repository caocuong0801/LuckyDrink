import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import 'ad_config.dart';

/// One anchored adaptive banner, meant for `Scaffold.bottomNavigationBar`.
///
/// - The slot keeps a fixed height while loading / loaded / failed, so nothing
///   above it moves when the ad arrives.
/// - A failed load (offline, no fill) just leaves the slot empty.
/// - Hidden while the keyboard is open.
/// - Renders nothing when ads are disabled (unsupported platform, tests, ADS_ENABLED=false).
class AdBanner extends StatefulWidget {
  const AdBanner({super.key});

  /// Slot height before the adaptive size is known (typical phone banner).
  static const fallbackHeight = 60.0;

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  double _height = AdBanner.fallbackHeight;
  int? _loadedWidth;

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  Future<void> _load(int width) async {
    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || size == null) return;
    final ad = BannerAd(
      adUnitId: AdConfig.bannerId,
      size: size,
      request: AdRequest(nonPersonalizedAds: AdConfig.nonPersonalizedAds),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _ad = null;
              _loaded = false;
            });
          }
        },
      ),
    );
    setState(() {
      _ad?.dispose();
      _ad = ad;
      _loaded = false;
      _height = size.height.toDouble();
    });
    await ad.load();
  }

  @override
  Widget build(BuildContext context) {
    if (!AdConfig.enabled) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    if (media.viewInsets.bottom > 0) return const SizedBox.shrink();
    final width = media.size.width.truncate();
    if (_loadedWidth != width) {
      _loadedWidth = width;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(width);
      });
    }
    return SafeArea(
      top: false,
      child: SizedBox(
        key: const ValueKey('ad_banner_slot'),
        height: _height,
        width: double.infinity,
        child: _loaded && _ad != null ? AdWidget(ad: _ad!) : null,
      ),
    );
  }
}
