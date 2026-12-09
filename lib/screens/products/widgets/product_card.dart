import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const Color kCardDark = Color(0xFF1C1C1E); 
const Color kAccentColor = Color(0xFFC6A87C);

class ProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final String Function(dynamic) formatPrice;
  final VoidCallback onTap;
  final int gridColumns;
  final ValueListenable<int>? carouselTick;
  final bool autoCycleImages;

  const ProductCard({
    super.key,
    required this.product,
    required this.formatPrice,
    required this.onTap,
    this.gridColumns = 1,
    this.carouselTick,
    this.autoCycleImages = true,
  });

  List<String> _collectUniqueImages(List<dynamic> variants) {
    final List<String> unique = [];
    final Set<String> seen = {};

    void addIfUnique(dynamic raw) {
      final String url = (raw ?? '').toString().trim();
      if (url.isNotEmpty && seen.add(url)) {
        unique.add(url);
      }
    }

    addIfUnique(product['image']);
    for (final v in variants) {
      if (v is Map) {
        addIfUnique(v['variant_image']);
      }
    }
    return unique;
  }

  Widget _buildLogoFallback() {
    return Opacity(
      opacity: 0.85,
      child: Image.asset(
        'assets/icon/app_icon.png',
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      ),
    );
  }

  Widget _buildNetworkImage(String url, {Key? key}) {
    return Image.network(
      url,
      key: key,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _buildLogoFallback(),
    );
  }

  Widget _buildProductImage(List<String> uniqueImages) {
    // ไม่มีรูป -> แสดงโลโก้แอปนิ่ง ๆ ไม่ต้องสลับ
    if (uniqueImages.isEmpty) {
      return _buildLogoFallback();
    }
    // ปิดสลับรูป หรือมีรูปเดียว (หรือรูปซ้ำกันหมด) -> แสดงนิ่ง ๆ
    if (!autoCycleImages || uniqueImages.length == 1 || carouselTick == null) {
      return _buildNetworkImage(uniqueImages.first);
    }

    return SmoothCyclingNetworkImage(
      images: uniqueImages,
      carouselTick: carouselTick!,
      fallback: _buildLogoFallback(),
      staggerSeed: (product['name'] ?? '').hashCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<dynamic> variants =
        (product['variants'] as List<dynamic>?) ?? const [];

    String priceText = "";
    if (product['minPrice'] == product['maxPrice']) {
      priceText = "฿${formatPrice(product['minPrice'])}";
    } else {
      priceText =
          "฿${formatPrice(product['minPrice'])} - ฿${formatPrice(product['maxPrice'])}";
    }

    final List<String> uniqueImages = _collectUniqueImages(variants);

    if (gridColumns >= 2) {
      final bool isDense = gridColumns >= 4;
      final bool isMedium = gridColumns == 3;
      final double cardRadius = isDense ? 8.0 : (isMedium ? 10.0 : 12.0);
      final double textPadH = isDense ? 5.0 : (isMedium ? 7.0 : 9.0);
      final double textPadV = isDense ? 5.0 : (isMedium ? 6.0 : 8.0);
      final String collectionLabel =
          (product["collection"] ?? '').toString().trim();

      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(cardRadius),
        child: Container(
          decoration: BoxDecoration(
            color: kCardDark,
            borderRadius: BorderRadius.circular(cardRadius),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: const Color(0xFF0F0F11),
                      child: _buildProductImage(uniqueImages),
                    ),
                    if (variants.isNotEmpty)
                      Positioned(
                        right: isDense ? 4 : 6,
                        bottom: isDense ? 4 : 6,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: isDense ? 4 : 6,
                            vertical: isDense ? 1.5 : 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(isDense ? 4 : 6),
                          ),
                          child: Text(
                            isDense
                                ? '${variants.length}'
                                : '${variants.length} รุ่นย่อย',
                            style: TextStyle(
                              color: kAccentColor,
                              fontSize: isDense ? 8.0 : (isMedium ? 8.5 : 9.0),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  textPadH,
                  textPadV,
                  textPadH,
                  textPadV,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isDense && !isMedium && collectionLabel.isNotEmpty) ...[
                      Text(
                        collectionLabel.toUpperCase(),
                        style: const TextStyle(
                          color: kAccentColor,
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 1),
                    ],
                    Text(
                      (product["name"] ?? '').toString(),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isDense ? 9.5 : (isMedium ? 10.5 : 11.5),
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: isDense ? 2 : (isMedium ? 3 : 4)),
                    Text(
                      priceText,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: isDense ? 8.5 : (isMedium ? 9.5 : 10.5),
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: kCardDark,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(10),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _buildProductImage(uniqueImages),
              ),
            ),
            const SizedBox(width: 12),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (product["collection"].toString().isNotEmpty)
                    Text(
                      product["collection"].toString().toUpperCase(),
                      style: const TextStyle(
                        color: kAccentColor,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    product["name"],
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      height: 1.2,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                  const SizedBox(height: 4),

                  Text(
                    priceText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: kAccentColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      "${variants.length} รุ่นย่อย",
                      style: const TextStyle(
                        color: kAccentColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.white24,
                size: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class SmoothCyclingNetworkImage extends StatefulWidget {
  final List<String> images;
  final ValueListenable<int> carouselTick;
  final Widget fallback;
  final int staggerSeed;

  const SmoothCyclingNetworkImage({
    super.key,
    required this.images,
    required this.carouselTick,
    required this.fallback,
    this.staggerSeed = 0,
  });

  @override
  State<SmoothCyclingNetworkImage> createState() =>
      _SmoothCyclingNetworkImageState();
}

class _SmoothCyclingNetworkImageState extends State<SmoothCyclingNetworkImage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnim;
  late String _prevUrl;
  late String _activeUrl;
  int _cursor = 0;
  int _requestId = 0;

  int get _staggerSlot => widget.staggerSeed.abs() % 4;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _fadeAnim = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
    _prevUrl = widget.images.first;
    _activeUrl = widget.images.first;
    _controller.value = 1.0;
    widget.carouselTick.addListener(_onTick);
  }

  @override
  void didUpdateWidget(covariant SmoothCyclingNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.carouselTick != widget.carouselTick) {
      oldWidget.carouselTick.removeListener(_onTick);
      widget.carouselTick.addListener(_onTick);
    }
    if (!widget.images.contains(_activeUrl)) {
      _cursor = 0;
      _prevUrl = widget.images.first;
      _activeUrl = widget.images.first;
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    widget.carouselTick.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onTick() async {
    if (!mounted || widget.images.length < 2) return;
    // เหลื่อมจังหวะแต่ละการ์ด (ทุก ~4 วินาที/ใบ) เพื่อไม่ให้ขยับพร้อมกันทั้งหน้าจอ
    if ((widget.carouselTick.value % 4) != _staggerSlot) return;

    _cursor = (_cursor + 1) % widget.images.length;
    final String nextUrl = widget.images[_cursor];
    if (nextUrl == _activeUrl) return;

    final int req = ++_requestId;
    try {
      await precacheImage(NetworkImage(nextUrl), context);
    } catch (_) {
      return;
    }

    if (!mounted || req != _requestId) return;
    setState(() {
      _prevUrl = _activeUrl;
      _activeUrl = nextUrl;
    });
    _controller.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // ภาพเดิมค้างเต็ม 100% ด้านล่าง -> ไม่มีทางเห็นพื้นหลังดำทะลุ/กระพริบ
        Image.network(
          _prevUrl,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => widget.fallback,
        ),
        FadeTransition(
          opacity: _fadeAnim,
          child: Image.network(
            _activeUrl,
            key: ValueKey<String>(_activeUrl),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => widget.fallback,
          ),
        ),
      ],
    );
  }
}
