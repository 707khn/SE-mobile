import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../utils/colors.dart';
import '../utils/lang.dart';
import '../utils/dimensions.dart';

/// Day-by-day header used by the screens that show one date at a time.
///
/// Beyond the arrows it names the weekday and opens a date picker on tap —
/// stepping a chevron twenty times to reach last month is not navigation.
class DayNavigator extends StatelessWidget {
  const DayNavigator({
    Key? key,
    required this.date,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
    this.onStep,
    this.canGoBack = true,
    this.canGoForward = true,
    this.selectableDay,
  }) : super(key: key);

  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  /// Своя стрелка вместо «± один день»: −1 назад, +1 вперёд. Нужна экрану,
  /// который листает не все дни подряд, а только некоторые (меню — только
  /// дни, на которые оно выложено).
  final ValueChanged<int>? onStep;

  /// Стрелка в эту сторону гаснет, когда листать туда некуда.
  final bool canGoBack;
  final bool canGoForward;

  /// Какие дни можно выбрать в календаре. Null — любые.
  final SelectableDayPredicate? selectableDay;

  /// Bounds for the picker. Defaults to two years around today.
  final DateTime? firstDate;
  final DateTime? lastDate;

  bool get _isToday {
    final now = DateTime.now();
    return date.year == now.year && date.month == now.month && date.day == now.day;
  }

  String get _label {
    final day = DateFormat('d MMMM', Lang.dates).format(date);
    if (_isToday) return '${'today'.tr}, $day';
    // Capitalised by hand rather than via intl's helper, whose nullability
    // differs between versions.
    final weekday = DateFormat('EEEE', Lang.dates).format(date);
    final named = weekday.isEmpty
        ? weekday
        : weekday[0].toUpperCase() + weekday.substring(1);
    return '$named, $day';
  }

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: firstDate ?? DateTime(now.year - 2),
      lastDate: lastDate ?? DateTime(now.year + 2),
      selectableDayPredicate: selectableDay,
      locale: const Locale('ru'),
    );
    if (selected != null) onChanged(selected);
  }

  void _step(int days) {
    HapticFeedback.selectionClick();
    if (onStep != null) {
      onStep!(days);
      return;
    }
    onChanged(date.add(Duration(days: days)));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.mainColor,
      padding: EdgeInsets.only(
        left: Dimensions.width20 / 2,
        right: Dimensions.width20 / 2,
        bottom: Dimensions.height30 * 0.5,
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left, color: Colors.white, size: 30),
            disabledColor: Colors.white24,
            onPressed: canGoBack ? () => _step(-1) : null,
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _pick(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        _label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_drop_down, color: Colors.white70, size: 20),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right, color: Colors.white, size: 30),
            disabledColor: Colors.white24,
            onPressed: canGoForward ? () => _step(1) : null,
          ),
        ],
      ),
    );
  }
}

/// Wraps [child] so a horizontal fling moves one day, matching the payslip
/// screen. [enabled] is false while a request is in flight.
class DaySwipeDetector extends StatelessWidget {
  const DaySwipeDetector({
    Key? key,
    required this.child,
    required this.onChanged,
    required this.date,
    this.enabled = true,
    this.onStep,
  }) : super(key: key);

  final Widget child;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final bool enabled;

  /// Как [DayNavigator.onStep]: своё «назад/вперёд» вместо ± одного дня.
  final ValueChanged<int>? onStep;

  void _step(int days) {
    if (onStep != null) {
      onStep!(days);
    } else {
      onChanged(date.add(Duration(days: days)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragEnd: !enabled
          ? null
          : (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity > 250) {
                _step(-1);
              } else if (velocity < -250) {
                _step(1);
              }
            },
      child: child,
    );
  }
}
