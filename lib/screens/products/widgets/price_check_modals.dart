import 'package:flutter/material.dart';

const Color kCardDark = Color(0xFF1C1C1E);
const Color kAccentColor = Color(0xFFC6A87C);

// 1. ฟังก์ชันแสดง Modal เลือกหมวดหมู่
void showCategoryFilterModal({
  required BuildContext context,
  required String selectedCategory,
  required Map<String, List<String>> categoryGroups,
  required Function(String) onCategorySelected,
}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) {
      return Container(
        height: MediaQuery.of(context).size.height * 0.75,
        decoration: const BoxDecoration(
          color: Color(0xFF151517),
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        padding: EdgeInsets.only(
          top: 12,
          bottom: MediaQuery.of(context).padding.bottom,
        ),
        child: Column(
          children: [
            Container(
              width: 45,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              "SELECT CATEGORY",
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(color: Colors.white10, height: 1),

            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                children: [
                  // ปุ่ม "ทั้งหมด" ไร้ขอบ กระชับ
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        Navigator.pop(context);
                        onCategorySelected('ทั้งหมด');
                      },
                      borderRadius: BorderRadius.circular(12),
                      splashColor: Colors.white.withValues(alpha: 0.1),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: selectedCategory == 'ทั้งหมด'
                              ? kAccentColor
                              : kCardDark,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          "แสดงสินค้าทั้งหมด",
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: selectedCategory == 'ทั้งหมด'
                                ? Colors.black
                                : Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  ...categoryGroups.entries.map((group) {
                    final isGroupSelected = selectedCategory == group.key;
                    final sortedCategories = List<String>.from(group.value)
                      ..sort(
                        (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                      );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ปุ่มเลือกหมวดหมู่ใหญ่ (ไร้ขอบ เรียบหรู)
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(context);
                              onCategorySelected(group.key);
                            },
                            borderRadius: BorderRadius.circular(12),
                            splashColor: kAccentColor.withValues(alpha: 0.18),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isGroupSelected ? kAccentColor : kCardDark,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.layers_outlined,
                                    color: isGroupSelected
                                        ? Colors.black
                                        : Colors.white70,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    "ดูทั้งหมดใน ${group.key}",
                                    style: TextStyle(
                                      color: isGroupSelected
                                          ? Colors.black
                                          : Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  const Spacer(),
                                  Icon(
                                    isGroupSelected
                                        ? Icons.check_rounded
                                        : Icons.keyboard_arrow_right_rounded,
                                    color: isGroupSelected
                                        ? Colors.black
                                        : Colors.white38,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),

                        // จัดเรียงหมวดย่อย A–Z เป็นกริด 2 คอลัมน์เท่ากันทุกช่อง
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: sortedCategories.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 4.2,
                              ),
                          itemBuilder: (context, index) {
                            final colName = sortedCategories[index];
                            final isSelected = selectedCategory == colName;
                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  Navigator.pop(context);
                                  onCategorySelected(colName);
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? kAccentColor
                                        : Colors.white.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          colName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isSelected
                                                ? Colors.black
                                                : Colors.white70,
                                            fontWeight: isSelected
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      if (isSelected)
                                        const Icon(
                                          Icons.check_rounded,
                                          size: 14,
                                          color: Colors.black,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 18),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

// 2. ฟังก์ชันแสดงรายละเอียดรุ่นย่อย
Future<void> showVariantDetailsModal({
  required BuildContext context,
  required Map<String, dynamic> product,
  required String Function(dynamic) formatPrice,
}) {
  List<Map<String, dynamic>> allVariants = List<Map<String, dynamic>>.from(
    product['variants'],
  );
  allVariants.sort(
    (a, b) => ((a['price'] ?? 0) as num).compareTo((b['price'] ?? 0) as num),
  );

  Set<String> uniqueFilms = {'ทั้งหมด'};
  for (var v in allVariants) {
    String filmName = v['film']?.toString().trim() ?? '';
    if (filmName.isNotEmpty) uniqueFilms.add(filmName);
  }
  List<String> filterOptions = uniqueFilms.toList();
  String selectedFilter = 'ทั้งหมด';

  return showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setModalState) {
          List<Map<String, dynamic>> displayVariants = allVariants.where((v) {
            if (selectedFilter == 'ทั้งหมด') return true;
            return (v['film']?.toString().trim() ?? '') == selectedFilter;
          }).toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.85,
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).padding.bottom,
            ),
            decoration: const BoxDecoration(
              color: Color(0xFF151517),
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
            ),
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product['collection'].toString().toUpperCase(),
                              style: const TextStyle(
                                color: kAccentColor,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              product['name'],
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white38,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                if (filterOptions.length > 1)
                  SizedBox(
                    height: 32,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: filterOptions.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        bool isSelected =
                            selectedFilter == filterOptions[index];
                        return GestureDetector(
                          onTap: () => setModalState(
                            () => selectedFilter = filterOptions[index],
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? kAccentColor
                                  : Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              filterOptions[index],
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.black
                                    : Colors.white70,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                const SizedBox(height: 12),
                const Divider(color: Colors.white10, height: 1),

                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
                    physics: const BouncingScrollPhysics(),
                    itemCount: displayVariants.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final v = displayVariants[index];
                      final patternName =
                          v['pattern'] ?? v['color'] ?? 'Standard';

                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: kCardDark,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                width: 58,
                                height: 58,
                                color: Colors.black38,
                                child: (v['variant_image'] != null)
                                    ? Image.network(
                                        v['variant_image'],
                                        fit: BoxFit.cover,
                                      )
                                    : const Icon(
                                        Icons.image,
                                        color: Colors.white12,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    patternName,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    "${v['film'] ?? ''}",
                                    style: TextStyle(
                                      color: kAccentColor.withValues(alpha: 0.85),
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    "${v['thickness_mm']}mm | ${v['width_mm']}x${v['length_mm']}mm",
                                    style: TextStyle(
                                      color: Colors.grey[500],
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(width: 8),
                            Text(
                              "฿${formatPrice(v['price'])}",
                              style: const TextStyle(
                                color: kAccentColor,
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
