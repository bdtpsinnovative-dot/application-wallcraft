import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../constants.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/app_menu_config_service.dart';

// 🌟 Import ชิ้นส่วนที่เราหั่นออกไปเมื่อกี้เข้ามาใช้งาน
import 'widgets/product_card.dart';
import 'widgets/price_check_modals.dart';
import '../image_ai/ai_image_search_screen.dart';

const Color kDarkBg = Color(0xFF0F0F11); 
const Color kCardDark = Color(0xFF1C1C1E); 
const Color kAccentColor = Color(0xFFC6A87C); 
const String _cacheKey = 'cached_products_list';
const String _gridColumnsPrefsKey = 'inventory_grid_columns_v2';
const String _autoCyclePrefsKey = 'inventory_auto_cycle_images_v1';

class PriceCheckScreen extends StatefulWidget {
  const PriceCheckScreen({super.key});

  @override
  State<PriceCheckScreen> createState() => _PriceCheckScreenState();
}

class _PriceCheckScreenState extends State<PriceCheckScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController(); 
  
  List<Map<String, dynamic>> _filteredProducts = [];
  bool _isLoading = false; 
  bool _isLoadingMore = false; 
  bool _hasMore = true; 
  String? _errorMessage; 
  Timer? _debounce; 
  final ValueNotifier<int> _carouselTick = ValueNotifier<int>(0);
  Timer? _carouselTimer;

  int _currentPage = 1;
  final int _limit = 50; 

  String _selectedCategory = 'ทั้งหมด';
  int _gridColumns = 4;
  bool _autoCycleImages = true;

  final Map<String, List<String>> _categoryGroups = {
    'CRAFT STONE': [
      'Tarra Stone', 'Panorama', 'Strength Rock', 'Geoform', 
      'Urban Form', 'Nature Grain', 'Rust', 'Finesse'
    ],
    'LUXE SERIES': [
      'Fabric', 'Leather', 'Metallic', 'Semi Outdoor', 
      'Signature', 'Stone', 'Velvet', 'Wood'
    ],
    'ESSENTIAL SERIES': [
      'Solid Panel', 'Hollow Core Panel', 'Decor Panel', 
      'Accessories', 'Aluminium & LED'
    ],
  };

  @override
  void initState() {
    super.initState();
    _syncCarouselTimer();
    unawaited(_loadGridColumnsPreference());
    _loadCacheAndFetch();
    
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
        if (!_isLoadingMore && _hasMore) {
          _loadMoreProducts();
        }
      }
    });
  }

  @override
  void dispose() {
    _carouselTimer?.cancel();
    _carouselTick.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    _debounce?.cancel(); 
    super.dispose();
  }

  String _formatPrice(dynamic priceData) {
    if (priceData == null) return "0.00";
    double rawPrice = (priceData as num).toDouble(); 
    int roundedPrice = rawPrice.round(); 
    return NumberFormat('#,##0.00').format(roundedPrice); 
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

  Future<void> _setGridColumns(int cols) async {
    if (cols == _gridColumns) return;
    double scrollRatio = 0.0;
    if (_scrollController.hasClients) {
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        scrollRatio = (_scrollController.offset / maxExtent).clamp(0.0, 1.0);
      }
    }

    setState(() => _gridColumns = cols);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final newMax = _scrollController.position.maxScrollExtent;
      if (newMax > 0 && scrollRatio > 0) {
        _scrollController.jumpTo((scrollRatio * newMax).clamp(0.0, newMax));
      }
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_gridColumnsPrefsKey, cols);
    } catch (_) {}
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
      color: kCardDark,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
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
                  color: selected ? kAccentColor : Colors.white54,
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
                  const Icon(Icons.check_rounded, color: kAccentColor, size: 16),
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
                color: _autoCycleImages ? kAccentColor : Colors.white54,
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
                      ? kAccentColor.withValues(alpha: 0.2)
                      : Colors.white10,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _autoCycleImages ? 'เปิด' : 'ปิด',
                  style: TextStyle(
                    color: _autoCycleImages ? kAccentColor : Colors.white54,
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

  Future<void> _openProductDetails(Map<String, dynamic> product) async {
    final stopwatch = Stopwatch()..start();

    _recordProductEngagement(
      product: product,
      durationSeconds: 1,
      isIdle: false,
    );

    await showVariantDetailsModal(
      context: context,
      product: product,
      formatPrice: _formatPrice,
    );

    stopwatch.stop();
    final durationSec = stopwatch.elapsed.inSeconds;
    final isIdle = durationSec > 180;
    final effectiveDuration = isIdle ? 180 : (durationSec < 1 ? 1 : durationSec);

    if (effectiveDuration > 1) {
      _recordProductEngagement(
        product: product,
        durationSeconds: effectiveDuration,
        isIdle: isIdle,
      );
    }
  }

  Future<void> _loadMoreProducts() async {
    setState(() {
      _isLoadingMore = true;
      _currentPage++;
    });
    await _fetchProducts(_searchController.text, isRefresh: false);
  }

  Future<void> _fetchProducts(String keyword, {bool isRefresh = true, bool isSilent = false, int? customLimit}) async {
    if (isRefresh) {
      setState(() {
        if (!isSilent) {
          _isLoading = true;
          _filteredProducts.clear();
        }
        _errorMessage = null; 
        _currentPage = 1;
        _hasMore = true;
      });
    }

    try {
      int requestLimit = customLimit ?? _limit;
      String urlString = '${AppConfig.baseUrl}/products?keyword=${Uri.encodeComponent(keyword)}&page=$_currentPage&limit=$requestLimit';
      
      if (_selectedCategory != 'ทั้งหมด') {
        if (_categoryGroups.containsKey(_selectedCategory)) {
          String subItems = _categoryGroups[_selectedCategory]!.join(',');
          urlString += '&collections=${Uri.encodeComponent(subItems)}';
        } else {
          urlString += '&collection=${Uri.encodeComponent(_selectedCategory)}';
        }
      }

      final url = Uri.parse(urlString);
      final response = await ApiService.get(url);

      if (response.statusCode == 200) {
        final decodedResponse = jsonDecode(response.body);
        
        if (decodedResponse['success'] == true) {
          final List<dynamic> rawData = decodedResponse['data'];
          
          if (mounted) {
            setState(() {
              if (rawData.length < _limit) {
                _hasMore = false;
              }
              
              if (isRefresh) {
                var listData = List<Map<String, dynamic>>.from(rawData);
                _filteredProducts = listData;
                // Save to SharedPreferences if it's a clean initial fetch
                if (keyword.isEmpty && _selectedCategory == 'ทั้งหมด' && customLimit == null) {
                  _saveToCache(_filteredProducts);
                }
              } else {
                _filteredProducts.addAll(List<Map<String, dynamic>>.from(rawData));
              }
            });
          }
        } else {
          throw "เซิร์ฟเวอร์เกิดข้อผิดพลาด กรุณาลองใหม่";
        }
      } else {
        throw "ไม่สามารถเชื่อมต่อระบบได้ (${response.statusCode})";
      }
    } on SocketException {
      if (mounted) setState(() => _errorMessage = "ขาดการเชื่อมต่ออินเทอร์เน็ต\nกรุณาตรวจสอบสัญญาณ Wi-Fi หรือ 4G/5G ของคุณ");
    } on TimeoutException {
      if (mounted) setState(() => _errorMessage = "เซิร์ฟเวอร์ใช้เวลาตอบกลับนานเกินไป\nกรุณาลองใหม่อีกครั้ง");
    } catch (e) {
      if (mounted) setState(() => _errorMessage = "เกิดข้อผิดพลาดบางอย่าง: ไม่สามารถดึงข้อมูลได้");
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _loadCacheAndFetch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? cachedData = prefs.getString(_cacheKey);
      
      if (cachedData != null && cachedData.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(cachedData);
        var listData = List<Map<String, dynamic>>.from(decoded);
        if (mounted) {
          setState(() {
            _filteredProducts = listData;
          });
        }
        // แอบโหลดเบื้องหลังเพื่ออัปเดตข้อมูลใหม่ล่าสุด
        _fetchProducts('', isRefresh: true, isSilent: true);
      } else {
        // ถ้าไม่มีแคช ให้ดึง 10 อันแรกมาโชว์ไวๆ ก่อน แล้วค่อยดึงเต็ม
        _fetchProducts('', isRefresh: true, customLimit: 10).then((_) {
          _fetchProducts('', isRefresh: true, isSilent: true);
        });
      }
    } catch (e) {
      _fetchProducts('', isRefresh: true);
    }
    
    _scrollController.addListener(() {
      if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
        if (!_isLoadingMore && _hasMore) {
          _loadMoreProducts();
        }
      }
    });
  }

  Future<void> _saveToCache(List<Map<String, dynamic>> products) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // เซฟ 50 รายการแรกลงเครื่อง
      await prefs.setString(_cacheKey, jsonEncode(products));
    } catch (e) {
      debugPrint('Cache Save Error: $e');
    }
  }

  void _onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _fetchProducts(query, isRefresh: true); 
    });
  }

  Future<void> _recordProductEngagement({
    required Map<String, dynamic> product,
    required int durationSeconds,
    required bool isIdle,
  }) async {
    final productId = product['id'];
    if (productId == null) return;
    try {
      final profile = await AuthService.getCurrentUserProfile();
      final url = Uri.parse('${AppConfig.baseUrl}/products/view');

      String device = 'app';
      if (kIsWeb) {
        device = 'web_flutter';
      } else {
        try {
          if (Platform.isAndroid) {
            device = 'app_android';
          } else if (Platform.isIOS) {
            device = 'app_ios';
          }
        } catch (_) {}
      }

      ApiService.post(
        url,
        body: jsonEncode({
          'productId': productId,
          'productName': product['name'] ?? 'ไม่มีชื่อสินค้า',
          'collection': product['collection'] ?? 'ทั่วไป',
          'viewerType': 'sales',
          'userId': profile['userId'] ?? '',
          'userEmail': profile['email'] ?? '',
          'userName': profile['displayName'] ?? 'พนักงานขาย',
          'durationSeconds': durationSeconds,
          'isIdle': isIdle,
          'device': device,
        }),
      ).ignore();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kDarkBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white), 
        title: const Text(
          'เช็คราคาสินค้า',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: true,
        actions: [
          _buildViewToggleButton(),
          IconButton(
            icon: const Icon(Icons.filter_list_rounded, color: Colors.white),
            onPressed: () {
              // 🌟 เรียกใช้ Modal เลือกหมวดหมู่ที่แยกไฟล์ไว้
              showCategoryFilterModal(
                context: context,
                selectedCategory: _selectedCategory,
                categoryGroups: _categoryGroups,
                onCategorySelected: (newCategory) {
                  if (_selectedCategory != newCategory) {
                    setState(() => _selectedCategory = newCategory);
                    _fetchProducts(_searchController.text, isRefresh: true);
                  }
                },
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: kCardDark,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'ค้นหาสินค้า...',
                        hintStyle: TextStyle(color: Colors.grey[600], fontSize: 13),
                        prefixIcon: const Icon(Icons.search_rounded, color: Colors.white70, size: 18),
                        prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, color: Colors.white54, size: 16),
                                onPressed: () {
                                  _searchController.clear();
                                  _fetchProducts('', isRefresh: true);
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<Map<String, bool>>(
                  valueListenable: AppMenuConfigService.visibility,
                  builder: (context, menuConfig, _) {
                    if (menuConfig['price_check_ai_search'] == false) {
                      return const SizedBox.shrink();
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'ค้นหารูปด้วย AI',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AiSearchScreen(),
                              ),
                            ),
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                              decoration: BoxDecoration(
                                color: kCardDark,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.tealAccent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.image_search_rounded,
                                    color: Colors.tealAccent,
                                    size: 18,
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'AI',
                                    style: TextStyle(
                                      color: Colors.tealAccent,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
            
            if (_selectedCategory != 'ทั้งหมด') ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded, color: kAccentColor, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    "หมวดหมู่: $_selectedCategory",
                    style: const TextStyle(color: kAccentColor, fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () {
                      setState(() => _selectedCategory = 'ทั้งหมด');
                      _fetchProducts(_searchController.text, isRefresh: true);
                    },
                    child: const Text(
                      "ล้างตัวกรอง",
                      style: TextStyle(color: Colors.white54, fontSize: 12, decoration: TextDecoration.underline),
                    ),
                  )
                ],
              ),
            ],
            
            const SizedBox(height: 10),

            Expanded(
              child: _isLoading 
                ? const Center(child: CircularProgressIndicator(color: kAccentColor))
                : _errorMessage != null
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.wifi_off_rounded, color: Colors.redAccent, size: 60),
                          const SizedBox(height: 16),
                          Text(
                            _errorMessage!, 
                            style: const TextStyle(color: Colors.white70, fontSize: 16, height: 1.5), 
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton.icon(
                            onPressed: () => _fetchProducts(_searchController.text, isRefresh: true),
                            icon: const Icon(Icons.refresh_rounded, size: 20),
                            label: const Text('ลองใหม่อีกครั้ง', style: TextStyle(fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kAccentColor,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          )
                        ],
                      ),
                    )
                  : _filteredProducts.isNotEmpty
                    ? CustomScrollView(
                        controller: _scrollController,
                        physics: const BouncingScrollPhysics(),
                        slivers: [
                          if (_gridColumns >= 2)
                            SliverGrid(
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _gridColumns,
                                crossAxisSpacing: _gridColumns >= 4 ? 6.0 : (_gridColumns == 3 ? 8.0 : 10.0),
                                mainAxisSpacing: _gridColumns >= 4 ? 6.0 : (_gridColumns == 3 ? 8.0 : 10.0),
                                childAspectRatio: _gridColumns >= 5
                                    ? 0.66
                                    : (_gridColumns == 4 ? 0.70 : (_gridColumns == 3 ? 0.72 : 0.78)),
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final product = _filteredProducts[index];
                                  return ProductCard(
                                    product: product,
                                    formatPrice: _formatPrice,
                                    gridColumns: _gridColumns,
                                    carouselTick: _carouselTick,
                                    autoCycleImages: _autoCycleImages,
                                    onTap: () => _openProductDetails(product),
                                  );
                                },
                                childCount: _filteredProducts.length,
                              ),
                            )
                          else
                            SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final product = _filteredProducts[index];
                                  return ProductCard(
                                    product: product,
                                    formatPrice: _formatPrice,
                                    gridColumns: 1,
                                    carouselTick: _carouselTick,
                                    autoCycleImages: _autoCycleImages,
                                    onTap: () => _openProductDetails(product),
                                  );
                                },
                                childCount: _filteredProducts.length,
                              ),
                            ),
                          if (_isLoadingMore)
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 20),
                                child: Center(child: CircularProgressIndicator(color: kAccentColor)),
                              ),
                            ),
                        ],
                      )
                    : Center(
                        child: Text('ไม่พบสินค้านี้ในระบบ', style: TextStyle(color: Colors.grey[600], fontSize: 16)),
                      ),
            ),
          ],
        ),
      ),
    );
  }
}