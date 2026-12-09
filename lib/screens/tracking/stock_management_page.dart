//lib/screens/tracking/stock_management_page.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../constants.dart';
import '../products/widgets/product_card.dart' show SmoothCyclingNetworkImage;

Widget _buildAppLogoFallback(double size) {
  return Opacity(
    opacity: 0.85,
    child: Image.asset(
      'assets/icon/app_icon.png',
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
    ),
  );
}

class StockManagementPage extends StatefulWidget {
  const StockManagementPage({super.key});

  @override
  _StockManagementPageState createState() => _StockManagementPageState();
}

class _StockManagementPageState extends State<StockManagementPage> {
  List<dynamic> _allStockList = [];
  List<dynamic> _filteredList = [];
  bool _isLoading = true;

  static const String _gridColumnsPrefsKey = 'inventory_grid_columns_v2';
  static const String _autoCyclePrefsKey = 'inventory_auto_cycle_images_v1';

  List<String> _seriesNames = [];
  String _selectedSeriesFilter = 'All';
  int _gridColumns = 4;
  bool _autoCycleImages = true;

  // 🌟 ธีม Monochrome Dark Luxury (สะอาดตา สไตล์ iOS แท้ ไม่ฉูดฉาด)
  final Color primaryColor = Colors.white;
  final Color bgColor = const Color(0xFF0F0F11);
  final Color cardColor = const Color(0xFF18181B); 
  final Color borderColor = const Color(0xFF27272A);

  final ValueNotifier<int> _carouselTick = ValueNotifier<int>(0);
  final ScrollController _scrollController = ScrollController();
  Timer? _carouselTimer;

  @override
  void initState() {
    super.initState();
    _syncCarouselTimer();
    unawaited(_loadGridColumnsPreference());
    fetchStockData();
  }

  @override
  void dispose() {
    _carouselTimer?.cancel();
    _carouselTick.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> fetchStockData() async {
    try {
      // ใช้ http.get แบบเดิมที่คุณแก้ไว้
      final response = await http.get(AppConfig.stockUrl);
      // (ถ้ามี Error ตรง Uri.parse ให้เอาออกเหลือแค่ AppConfig.stockUrl เหมือนเดิมนะครับ)
      
      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = json.decode(response.body);
        if (responseData['success'] == true) {
          final data = responseData['data'] as List<dynamic>;

          final seriesSet = data
              .map((item) => item['series']?.toString() ?? '-')
              .where((s) => s != '-')
              .toSet();

          setState(() {
            _allStockList = data;
            _filteredList = data;
            _seriesNames = ['All', ...seriesSet.toList()];
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      print('Error: $e');
      setState(() => _isLoading = false);
    }
  }

  void _applyFilter(String seriesName) {
    setState(() {
      _selectedSeriesFilter = seriesName;
      if (seriesName == 'All') {
        _filteredList = _allStockList;
      } else {
        _filteredList = _allStockList
            .where((item) => item['series'] == seriesName)
            .toList();
      }
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _syncCarouselTimer() {
    _carouselTimer?.cancel();
    _carouselTimer = null;
    if (_autoCycleImages) {
      _carouselTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) {
        if (mounted) {
          _carouselTick.value++;
        }
      });
    }
  }

  Future<void> _loadGridColumnsPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_gridColumnsPrefsKey);
      final savedAutoCycle = prefs.getBool(_autoCyclePrefsKey);
      if (!mounted) return;
      setState(() {
        if (saved != null && saved >= 1 && saved <= 5) {
          _gridColumns = saved;
        }
        if (savedAutoCycle != null) {
          _autoCycleImages = savedAutoCycle;
          _syncCarouselTimer();
        }
      });
    } catch (_) {}
  }

  Future<void> _toggleAutoCycleImages() async {
    final next = !_autoCycleImages;
    setState(() {
      _autoCycleImages = next;
      _syncCarouselTimer();
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoCyclePrefsKey, next);
    } catch (_) {}
  }

  void _setGridColumns(int cols) {
    if (cols < 1 || cols > 5 || cols == _gridColumns) return;

    double progress = 0.0;
    if (_scrollController.hasClients) {
      final pos = _scrollController.position;
      if (pos.maxScrollExtent > 0) {
        progress = (pos.pixels / pos.maxScrollExtent).clamp(0.0, 1.0);
      }
    }

    setState(() => _gridColumns = cols);
    unawaited(
      SharedPreferences.getInstance()
          .then((prefs) => prefs.setInt(_gridColumnsPrefsKey, cols))
          .catchError((_) => false),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final double newMax = _scrollController.position.maxScrollExtent;
      final double target = (progress * newMax).clamp(0.0, newMax);
      _scrollController.jumpTo(target);
    });
  }

  // จัดกลุ่มตาม Item Name
  Map<String, List<dynamic>> get _groupedStock {
    Map<String, List<dynamic>> grouped = {};
    for (var item in _filteredList) {
      final itemName = item['item_name'] ?? 'Unknown Item';
      if (!grouped.containsKey(itemName)) {
        grouped[itemName] = [];
      }
      grouped[itemName]!.add(item);
    }
    return grouped;
  }

  // ดึงรายการรูปภาพและสีที่ไม่ซ้ำกันของกลุ่มสินค้าสำหรับแสดงวนสลับ
  List<Map<String, String>> _getGroupMedia(List<dynamic> items) {
    final Set<String> seenUrls = {};
    final List<Map<String, String>> media = [];
    for (final item in items) {
      final String url = item['catalog_image']?.toString().trim() ?? '';
      if (url.isNotEmpty && seenUrls.add(url)) {
        final String color = item['color']?.toString().trim() ?? '';
        media.add({'image': url, 'color': color});
      }
    }
    return media;
  }

  Widget _buildNetworkThumb(String url, double fallbackIconSize, {Key? key}) {
    return Image.network(
      url,
      key: key,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => _buildAppLogoFallback(fallbackIconSize),
    );
  }

  Widget _buildCyclingImage(
    List<Map<String, String>> media, {
    required bool showOverlay,
    required double fallbackIconSize,
  }) {
    if (media.isEmpty) {
      return _buildAppLogoFallback(fallbackIconSize);
    }

    if (media.length == 1 || !_autoCycleImages) {
      final String singleColor = media.first['color'] ?? '';
      if (!showOverlay || singleColor.isEmpty || singleColor == '-') {
        return _buildNetworkThumb(media.first['image']!, fallbackIconSize);
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          _buildNetworkThumb(media.first['image']!, fallbackIconSize),
          Positioned(
            left: 6,
            bottom: 6,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 92),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                singleColor,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: _carouselTick,
      builder: (context, tick, _) {
        final int index = tick % media.length;
        final Map<String, String> current = media[index];
        final String currentColor = current['color'] ?? '';

        return Stack(
          fit: StackFit.expand,
          children: [
            SmoothCyclingNetworkImage(
              images: media.map((m) => m['image']!).toList(),
              carouselTick: _carouselTick,
              fallback: _buildAppLogoFallback(fallbackIconSize),
              staggerSeed: media.first['image'].hashCode,
            ),
            if (showOverlay) ...[
              if (currentColor.isNotEmpty && currentColor != '-')
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 92),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      currentColor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: media.length <= 5
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(media.length, (i) {
                            final bool active = i == index;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              margin: EdgeInsets.only(right: i == media.length - 1 ? 0 : 3),
                              width: active ? 8 : 4,
                              height: 4,
                              decoration: BoxDecoration(
                                color: active ? Colors.white : Colors.white.withValues(alpha: 0.4),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            );
                          }),
                        )
                      : Text(
                          '${index + 1}/${media.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ] else
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    '${media.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 8,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  int get _totalGroups => _groupedStock.keys.length;
  
  int get _totalQuantity {
    return _filteredList.fold(0, (sum, item) {
      final qty = item['qty'];
      if (qty is int) return sum + qty;
      if (qty is String) return sum + (int.tryParse(qty) ?? 0);
      return sum;
    });
  }

  void _showFilterModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4))),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14.0, horizontal: 20),
                child: Row(
                  children: [
                    Icon(Icons.filter_alt_rounded, color: Colors.white70, size: 18),
                    SizedBox(width: 10),
                    Text("Filter by Series", style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const Divider(color: Colors.white12, height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _seriesNames.length,
                  itemBuilder: (context, index) {
                    final name = _seriesNames[index];
                    final isSelected = name == _selectedSeriesFilter;
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                      title: Text(name, style: TextStyle(
                        color: isSelected ? primaryColor : Colors.white70,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        fontSize: 13.5,
                      )),
                      trailing: isSelected ? Icon(Icons.check_circle_rounded, color: primaryColor, size: 18) : null,
                      onTap: () {
                        _applyFilter(name);
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupedData = _groupedStock;
    final itemNames = groupedData.keys.toList();

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Inventory Master',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: 0.3)),
        actions: [
          _buildViewToggleButton(),
          _buildFilterButton(),
          const SizedBox(width: 6),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: primaryColor))
          : Column(
              children: [
                _buildDashboard(),
                Expanded(
                  child: CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          _gridColumns >= 4 ? 10 : 14,
                          2,
                          _gridColumns >= 4 ? 10 : 14,
                          20,
                        ),
                        sliver: _gridColumns >= 2
                            ? SliverGrid(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: _gridColumns,
                                  crossAxisSpacing: _gridColumns >= 4 ? 6 : (_gridColumns == 3 ? 8 : 10),
                                  mainAxisSpacing: _gridColumns >= 4 ? 6 : (_gridColumns == 3 ? 8 : 10),
                                  childAspectRatio: _gridColumns >= 5
                                      ? 0.68
                                      : (_gridColumns == 4
                                            ? 0.70
                                            : (_gridColumns == 3 ? 0.72 : 0.78)),
                                ),
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final itemName = itemNames[index];
                                    final itemsInGroup = groupedData[itemName]!;
                                    return _buildGroupGridCard(itemName, itemsInGroup);
                                  },
                                  childCount: itemNames.length,
                                ),
                              )
                            : SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final itemName = itemNames[index];
                                    final itemsInGroup = groupedData[itemName]!;
                                    return _buildGroupCard(itemName, itemsInGroup);
                                  },
                                  childCount: itemNames.length,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildViewToggleButton() {
    const List<Map<String, dynamic>> layoutOptions = [
      {'cols': 1, 'label': 'แนวนอน (1 คอลัมน์)', 'icon': Icons.view_list_rounded},
      {'cols': 2, 'label': '2 คอลัมน์', 'icon': Icons.grid_view_rounded},
      {'cols': 3, 'label': '3 คอลัมน์', 'icon': Icons.grid_on_rounded},
      {'cols': 4, 'label': '4 คอลัมน์ (มาตรฐาน)', 'icon': Icons.apps_rounded},
      {'cols': 5, 'label': '5 คอลัมน์ (ภาพรวม)', 'icon': Icons.apps_rounded},
    ];

    return PopupMenuButton<int>(
      tooltip: 'เลือกจำนวนคอลัมน์',
      initialValue: _gridColumns,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      onSelected: (value) {
        if (value == -1) {
          _toggleAutoCycleImages();
        } else {
          _setGridColumns(value);
        }
      },
      itemBuilder: (context) => [
        ...layoutOptions.map((opt) {
          final int cols = opt['cols'] as int;
          final bool selected = cols == _gridColumns;
          return PopupMenuItem<int>(
            value: cols,
            height: 42,
            child: Row(
              children: [
                Icon(
                  opt['icon'] as IconData,
                  color: selected ? Colors.white : Colors.white54,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    opt['label'] as String,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(Icons.check_rounded, color: Colors.white, size: 16),
              ],
            ),
          );
        }),
        const PopupMenuDivider(height: 1),
        PopupMenuItem<int>(
          value: -1,
          height: 42,
          child: Row(
            children: [
              Icon(
                _autoCycleImages
                    ? Icons.motion_photos_on_rounded
                    : Icons.motion_photos_paused_rounded,
                color: _autoCycleImages ? Colors.white : Colors.white54,
                size: 18,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'สลับรูปอัตโนมัติ',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: _autoCycleImages
                      ? Colors.white.withValues(alpha: 0.16)
                      : Colors.white10,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _autoCycleImages ? 'เปิด' : 'ปิด',
                  style: TextStyle(
                    color: _autoCycleImages ? Colors.white : Colors.white54,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(
              _gridColumns == 1 ? Icons.view_list_rounded : Icons.grid_view_rounded,
              color: Colors.white,
              size: 22,
            ),
            if (_gridColumns >= 2)
              Positioned(
                right: -6,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$_gridColumns',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterButton() {
    final bool hasFilter = _selectedSeriesFilter != 'All';
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          tooltip: hasFilter ? 'ตัวกรอง: $_selectedSeriesFilter' : 'ตัวกรอง',
          icon: Icon(
            hasFilter ? Icons.filter_list_alt : Icons.filter_list_rounded,
            color: hasFilter ? Colors.white : Colors.white70,
            size: 22,
          ),
          onPressed: _showFilterModal,
        ),
        if (hasFilter)
          Positioned(
            top: 10,
            right: 10,
            child: Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: Colors.redAccent,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDashboard() {
    final double hPad = _gridColumns >= 4 ? 10.0 : 14.0;
    return Container(
      margin: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_2_outlined, color: Colors.white38, size: 12),
              const SizedBox(width: 5),
              Text(
                '$_totalGroups',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 4),
              const Text(
                'กลุ่มสินค้า',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.layers_outlined, color: Colors.white38, size: 12),
              const SizedBox(width: 5),
              const Text(
                'สต็อกรวม',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
              const SizedBox(width: 5),
              Text(
                '$_totalQuantity',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _sumIntField(List<dynamic> items, String key) {
    return items.fold(0, (sum, item) {
      final val = item[key];
      if (val is int) return sum + val;
      if (val is String) return sum + (int.tryParse(val) ?? 0);
      return sum;
    });
  }

  Widget _buildGroupGridCard(String itemName, List<dynamic> items) {
    final String seriesName = items.isNotEmpty ? (items.first['series'] ?? '-') : '-';
    final List<Map<String, String>> groupMedia = _getGroupMedia(items);
    final int groupTotalQty = _sumIntField(items, 'qty');
    final int groupPendingQty = _sumIntField(items, 'pending_qty');
    final bool isOutOfStock = groupTotalQty <= 0;

    final bool isDense = _gridColumns >= 4;
    final bool isMedium = _gridColumns == 3;
    final double cardRadius = isDense ? 8.0 : (isMedium ? 10.0 : 12.0);
    final double textPadH = isDense ? 5.0 : (isMedium ? 7.0 : 9.0);
    final double textPadV = isDense ? 5.0 : (isMedium ? 6.0 : 8.0);
    final double fallbackIconSize = isDense ? 18.0 : (isMedium ? 22.0 : 26.0);

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => StockDetailScreen(
              itemName: itemName,
              seriesName: seriesName,
              items: items,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(cardRadius),
      child: Container(
        decoration: BoxDecoration(
          color: cardColor,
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
                    color: bgColor,
                    child: _buildCyclingImage(
                      groupMedia,
                      showOverlay: !isDense,
                      fallbackIconSize: fallbackIconSize,
                    ),
                  ),
                  if (groupPendingQty > 0)
                    Positioned(
                      top: isDense ? 4 : 6,
                      right: isDense ? 4 : 6,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isDense ? 4 : 5,
                          vertical: isDense ? 1 : 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(isDense ? 4 : 5),
                        ),
                        child: Text(
                          isDense ? '$groupPendingQty' : 'รอส่ง $groupPendingQty',
                          style: TextStyle(
                            color: Colors.orangeAccent,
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
              padding: EdgeInsets.fromLTRB(textPadH, textPadV, textPadH, textPadV),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    itemName,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: isDense ? 9.5 : (isMedium ? 10.5 : 11.5),
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (!isDense && !isMedium) ...[
                    const SizedBox(height: 1),
                    Text(
                      seriesName,
                      style: const TextStyle(color: Colors.white38, fontSize: 9.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  SizedBox(height: isDense ? 2 : (isMedium ? 3 : 5)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              'สต็อก ',
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: isDense ? 8.0 : (isMedium ? 9.0 : 9.5),
                              ),
                            ),
                            Text(
                              groupTotalQty.toString(),
                              style: TextStyle(
                                color: isOutOfStock ? Colors.redAccent : Colors.white,
                                fontSize: isDense ? 10.0 : (isMedium ? 11.5 : 12.5),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isDense)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${items.length} ขนาด',
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: isMedium ? 8.5 : 9.5,
                              ),
                            ),
                            if (!isMedium)
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white24,
                                size: 13,
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroupCard(String itemName, List<dynamic> items) {
    final String seriesName = items.isNotEmpty ? (items.first['series'] ?? '-') : '-';
    final List<Map<String, String>> groupMedia = _getGroupMedia(items);
    final int groupTotalQty = _sumIntField(items, 'qty');
    final int groupPendingQty = _sumIntField(items, 'pending_qty');

    final bool isOutOfStock = groupTotalQty <= 0;

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => StockDetailScreen(
              itemName: itemName,
              seriesName: seriesName,
              items: items,
            ),
          ),
        );
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: _buildCyclingImage(
                    groupMedia,
                    showOverlay: false,
                    fallbackIconSize: 22,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      itemName,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      seriesName,
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // 🌟 โซนสต็อก & ขนาด (Typography สะอาดตา สไตล์ iOS แท้ ไม่มีกรอบบล็อก)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      if (groupPendingQty > 0) ...[
                        Text(
                          'รอส่ง $groupPendingQty',
                          style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      const Text(
                        'สต็อก ',
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        groupTotalQty.toString(),
                        style: TextStyle(
                          color: isOutOfStock ? Colors.redAccent : Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "${items.length} ขนาด",
                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 16),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 🌟 หน้า Detail
// ============================================================================
class StockDetailScreen extends StatelessWidget {
  final String itemName;
  final String seriesName;
  final List<dynamic> items;

  const StockDetailScreen({
    super.key,
    required this.itemName,
    required this.seriesName,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    const Color bgColor = Color(0xFF0F0F11);
    const Color cardColor = Color(0xFF18181B);
    const Color borderColor = Color(0xFF27272A);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(itemName, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            Text(seriesName, style: const TextStyle(color: Colors.white38, fontSize: 12)),
          ],
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          
          final h = item['height_mm'] ?? '0';
          final w = item['width_mm'] ?? '0';
          final t = item['thickness_mm'] ?? '0';
          final sizeText = "$h x $w x $t mm";
          
          final qty = item['qty'].toString();
          final int qtyNum = int.tryParse(qty) ?? 0;

          // 🌟 ตัวแปรเก็บยอด Pending
          final pendingQty = item['pending_qty']?.toString() ?? '0';
          final int pendingNum = int.tryParse(pendingQty) ?? 0;

          final bool isOutOfStock = qtyNum <= 0;

          final String? imageUrl = item['catalog_image']?.toString();
          final String sku = item['catalog_sku']?.toString() ?? '-';

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: borderColor),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: imageUrl != null && imageUrl.isNotEmpty
                            ? Image.network(
                                imageUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => _buildAppLogoFallback(20),
                              )
                            : _buildAppLogoFallback(22),
                      ),
                    ),
                    const SizedBox(width: 12),
                    
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.palette_outlined, color: Colors.white38, size: 13),
                              const SizedBox(width: 5),
                              Expanded(child: Text("สี: ${item['color'] ?? '-'}", style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold))),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.straighten_outlined, color: Colors.white38, size: 13),
                              const SizedBox(width: 5),
                              Text("ขนาด: $sizeText", style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.qr_code_2_rounded, color: Colors.white38, size: 13),
                              const SizedBox(width: 5),
                              Text("SKU: $sku", style: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 11, fontFamily: 'monospace')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Divider(color: borderColor, height: 1),
                ),
                
                // 🌟 Footer QTY & Pending (Typography สะอาดตา สไตล์ iOS แท้ ไม่มีกรอบบล็อก)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text("วัสดุ: ${item['material'] ?? '-'}", style: const TextStyle(color: Colors.white38, fontSize: 12)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        if (pendingNum > 0) ...[
                          const Text("รอส่ง ", style: TextStyle(color: Colors.white38, fontSize: 12)),
                          Text(
                            pendingQty,
                            style: const TextStyle(color: Colors.orangeAccent, fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 14),
                        ],
                        const Text(
                          "สต็อก ",
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                        Text(
                          qty,
                          style: TextStyle(
                            color: isOutOfStock ? Colors.redAccent : Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              ],
            ),
          );
        },
      ),
    );
  }
}