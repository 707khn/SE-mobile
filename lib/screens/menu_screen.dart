import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../utils/desktop.dart';
import 'package:intl/intl.dart';

import '../requests/menu_request.dart';
import '../utils/dimensions.dart';
import '../utils/role_helper.dart';
import '../utils/offline_cache.dart';
import '../widgets/app_drawer.dart';
import '../widgets/offline_notice.dart';
import '../widgets/custom_text.dart';
import '../widgets/day_navigator.dart';
import '../widgets/skeleton.dart';
import 'menu_edit_screen.dart';
import '../utils/app_theme.dart';
import '../utils/load_problem.dart';
import '../widgets/load_error_view.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({Key? key, this.onNavigate, this.job = ''}) : super(key: key);

  /// Supplied inside the bottom-nav shell: enables the shared drawer and
  /// lets it switch tab. Null on drill-down views, which keep a back arrow.
  final ValueChanged<int>? onNavigate;

  /// Job title of the signed-in user; decides who sees the edit button.
  final String job;

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  DateTime _selectedDate = DateTime.now();
  bool _loading = false;
  bool _error = false;
  LoadProblem? _problem;
  List<dynamic> _items = [];
  DateTime? _cachedAt;

  /// Дни, на которые меню выложено. Null — не знаем (нет связи и нет
  /// сохранённого): тогда листаем все дни подряд, как раньше.
  MenuDays? _days;

  /// Сотрудник листает только дни с меню; администратор системы видит все
  /// дни — ему пустой день нужен, чтобы заметить, что меню не выложено.
  bool get _onlyMenuDays =>
      !isSystemAdmin(widget.job) && _days != null && !_days!.all;

  /// Меню не выложено ни на один день — показываем пустой экран без дат.
  bool get _noMenuDays => _onlyMenuDays && _days!.dates.isEmpty;

  /// Номер последней загрузки. Стрелки работают и пока день грузится, и в
  /// столовой, где связь то есть, то нет, ответ за среду мог прийти позже
  /// ответа за четверг — и под «четвергом» стояло меню среды.
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _reload(pickToday: true);
  }

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _hasMenu(DateTime d) {
    final day = _dayOf(d);
    return _days!.dates.contains(day);
  }

  /// Ближайший к сегодня день с меню: сегодня, иначе ближайший следующий,
  /// иначе последний прошедший.
  DateTime? _nearestMenuDay() {
    final dates = _days!.dates;
    if (dates.isEmpty) return null;
    final today = _dayOf(DateTime.now());
    for (final d in dates) {
      if (!d.isBefore(today)) return d;
    }
    return dates.last;
  }

  DateTime? _menuDayFrom(DateTime from, int direction) {
    final day = _dayOf(from);
    final dates = _days!.dates;
    if (direction < 0) {
      for (final d in dates.reversed) {
        if (d.isBefore(day)) return d;
      }
    } else {
      for (final d in dates) {
        if (d.isAfter(day)) return d;
      }
    }
    return null;
  }

  bool _canStep(int direction) =>
      !_onlyMenuDays || _menuDayFrom(_selectedDate, direction) != null;

  void _step(int direction) {
    final DateTime? next = _onlyMenuDays
        ? _menuDayFrom(_selectedDate, direction)
        : _selectedDate.add(Duration(days: direction));
    if (next == null) return;
    setState(() => _selectedDate = next);
    _loadMenu();
  }

  /// Заново спрашивает, на какие дни есть меню, и грузит выбранный день.
  /// Если выбранный день оказался пустым (или экран только открылся с
  /// пустым сегодня) — переходит на ближайший день с меню.
  Future<void> _reload({bool pickToday = false}) async {
    final seq = ++_loadSeq;
    setState(() { _loading = true; _error = false; });
    final days = await getMenuDays();
    if (!mounted || seq != _loadSeq) return;
    _days = days;
    if (_onlyMenuDays) {
      final keep = !pickToday && _hasMenu(_selectedDate);
      final pick = keep ? _selectedDate : _nearestMenuDay();
      if (pick == null) {
        setState(() { _loading = false; _items = []; _cachedAt = null; });
        return;
      }
      _selectedDate = pick;
    }
    await _loadMenu();
  }

  Future<void> _loadMenu() async {
    final seq = ++_loadSeq;
    setState(() { _loading = true; _error = false; });
    final dateStr = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final result = await getMenuForDate(dateStr);
    if (!mounted || seq != _loadSeq) return;
    setState(() {
      _loading = false;
      _cachedAt = cachedAt(result);
      if (result['message'] == 'Success') {
        _items = result['items'] as List<dynamic>;
      } else {
        _items = [];
        // Пустой день сервер отдаёт как Success с пустым списком, так что
        // Failure — это всегда сбой. Раньше здесь проверялось `items == null`,
        // а сбой приходил с пустым списком: без связи и без сохранённого
        // человек видел «меню не опубликовано» вместо «нет связи».
        _problem = problemIn(result);
        _error = true;
      }
    });
  }

  Map<String, List<Map<String, dynamic>>> _groupByCategory() {
    final map = <String, List<Map<String, dynamic>>>{};
    for (final item in _items) {
      final cat = (item['category'] as String?) ?? '—';
      map.putIfAbsent(cat, () => []).add(item as Map<String, dynamic>);
    }
    return map;
  }

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.pageColor,
      drawer: widget.onNavigate == null || sidebarShown(context)
          ? null
          : AppDrawer(onNavigate: widget.onNavigate, currentIndex: 4),
      appBar: AppBar(
        leading: widget.onNavigate == null || sidebarShown(context)
            ? null
            : Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.menu),
                  tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
        title: BigText(content: 'canteen_menu'.tr, color: Colors.white),
        actions: [
          if (!_isToday && (!_onlyMenuDays || _hasMenu(DateTime.now())))
            IconButton(
              icon: const Icon(Icons.today),
              tooltip: 'today'.tr,
              onPressed: () {
                setState(() => _selectedDate = DateTime.now());
                _loadMenu();
              },
            ),
          if (canEditMenu(widget.job))
            IconButton(
              icon: const Icon(Icons.edit_calendar),
              tooltip: 'menu_edit_title'.tr,
              onPressed: () async {
                await Get.to(() => MenuEditScreen(initialDate: _selectedDate));
                _reload();
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        color: context.accentColor,
        onRefresh: _reload,
        child: DaySwipeDetector(
          date: _selectedDate,
          enabled: !_loading && !_noMenuDays,
          onChanged: (d) {
            setState(() => _selectedDate = d);
            _loadMenu();
          },
          onStep: _step,
          child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: OfflineNotice(at: _cachedAt, onRetry: _loadMenu)),
            if (!_noMenuDays)
              SliverToBoxAdapter(child: _buildDateNavigation()),
            if (_loading)
              const SliverToBoxAdapter(child: SkeletonList(rows: 5))
            else if (_error)
              SliverFillRemaining(child: _buildError())
            else if (_noMenuDays)
              SliverFillRemaining(child: _buildEmpty('no_menu_yet'))
            else if (_items.isEmpty)
              SliverFillRemaining(child: _buildEmpty('no_menu_today'))
            else
              _buildMenuList(),
          ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateNavigation() {
    final only = _onlyMenuDays;
    return DayNavigator(
      date: _selectedDate,
      onChanged: (d) {
        setState(() => _selectedDate = d);
        _loadMenu();
      },
      onStep: _step,
      canGoBack: _canStep(-1),
      canGoForward: _canStep(1),
      // Календарь не даёт выбрать пустой день. Границы — первый и последний
      // день с меню: иначе календарь открывается на месяцах без единого дня.
      selectableDay: only ? _hasMenu : null,
      firstDate: only ? _days!.dates.first : null,
      lastDate: only ? _days!.dates.last : null,
    );
  }

  Widget _buildEmpty(String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.restaurant, size: 72, color: context.hairlineColor),
          SizedBox(height: Dimensions.height30 / 2),
          BigText(content: message.tr, color: context.mutedColor),
        ],
      ),
    );
  }

  Widget _buildError() =>
      LoadErrorView(problem: _problem, onRetry: _loadMenu);

  SliverList _buildMenuList() {
    final grouped = _groupByCategory();
    final categories = grouped.keys.toList();
    final tiles = <Widget>[];

    for (final cat in categories) {
      tiles.add(_buildCategoryHeader(cat));
      for (final item in grouped[cat]!) {
        tiles.add(_buildItemTile(item));
      }
    }

    tiles.add(SizedBox(height: Dimensions.height30));

    return SliverList(
      delegate: SliverChildListDelegate(tiles),
    );
  }

  Widget _buildCategoryHeader(String category) {
    return Container(
      margin: EdgeInsets.only(
        top: Dimensions.height30 * 0.6,
        left: Dimensions.width20,
        right: Dimensions.width20,
        bottom: 4,
      ),
      child: Text(
        category,
        style: TextStyle(
          color: context.accentColor,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildItemTile(Map<String, dynamic> item) {
    final name = item['name'] as String? ?? '—';
    final price = item['price'];
    final priceStr = price != null
        ? NumberFormat('#,##0', 'ru').format(price) + ' ₸'
        : '';

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: Dimensions.width20,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: context.cardSurface,
        borderRadius: BorderRadius.circular(10),
        boxShadow: context.cardShadow,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(name, style: const TextStyle(fontSize: 15)),
            ),
            if (priceStr.isNotEmpty) ...[
              const SizedBox(width: 10),
              Text(
                priceStr,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: context.accentColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
