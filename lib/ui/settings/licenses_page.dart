import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../browse_widgets/layout.dart';
import '../widgets/app_icon.dart';
import '../widgets/kit.dart';
import 'settings_widgets.dart';

/// Opens aMusic's native HugeIcons-based open-source licenses browser.
Future<void> showLicensesPage(
  BuildContext context, {
  required String appName,
  String? appVersion,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LicensesPage(appName: appName, appVersion: appVersion),
    ),
  );
}

class _PackageLicenses {
  const _PackageLicenses({required this.name, required this.entries});

  final String name;
  final List<LicenseEntry> entries;
}

/// Native aMusic open-source licenses page backed by [LicenseRegistry.licenses].
class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key, required this.appName, this.appVersion});

  final String appName;
  final String? appVersion;

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  List<_PackageLicenses>? _packages;
  Object? _error;
  String _query = '';
  bool _searchFocused = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(_onSearchFocus);
    _loadLicenses();
  }

  @override
  void dispose() {
    _searchFocus
      ..removeListener(_onSearchFocus)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchFocus() {
    if (_searchFocused != _searchFocus.hasFocus) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  Future<void> _loadLicenses() async {
    try {
      final grouped = <String, List<LicenseEntry>>{};
      var processed = 0;

      await for (final entry in LicenseRegistry.licenses) {
        for (final rawName in entry.packages) {
          final name = rawName.trim();
          if (name.isEmpty) continue;
          (grouped[name] ??= <LicenseEntry>[]).add(entry);
        }
        // Yield periodically so route transitions and scrolling stay smooth.
        if (++processed % 32 == 0) {
          await Future<void>.delayed(Duration.zero);
          if (!mounted) return;
        }
      }

      final sortedNames = grouped.keys.toList()
        ..sort((a, b) {
          final cmp = a.toLowerCase().compareTo(b.toLowerCase());
          return cmp != 0 ? cmp : a.compareTo(b);
        });

      final packages = <_PackageLicenses>[
        for (final name in sortedNames)
          _PackageLicenses(
            name: name,
            entries: List<LicenseEntry>.unmodifiable(grouped[name]!),
          ),
      ];

      if (!mounted) return;
      setState(() => _packages = packages);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  void _onQueryChanged(String value) {
    final trimmed = value.trim().toLowerCase();
    if (trimmed != _query) {
      setState(() => _query = trimmed);
    }
  }

  void _clearQuery() {
    _searchController.clear();
    if (_query.isNotEmpty) {
      setState(() => _query = '');
    }
  }

  void _openDetail(_PackageLicenses package) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _LicenseDetailPage(package: package),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final top = MediaQuery.paddingOf(context).top;
    final packages = _packages;
    final filtered = packages == null
        ? const <_PackageLicenses>[]
        : _query.isEmpty
        ? packages
        : packages
              .where((pkg) => pkg.name.toLowerCase().contains(_query))
              .toList(growable: false);

    final totalLicenses = packages == null
        ? 0
        : packages.fold<int>(0, (sum, pkg) => sum + pkg.entries.length);

    return Scaffold(
      backgroundColor: context.scaffoldBackground,
      body: Column(
        children: [
          SizedBox(height: top),
          const ContentBox(child: PageHeader(title: '开源许可')),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverContent(
                  horizontal: AppMetrics.gutter,
                  top: 8,
                  bottom: 14,
                  sliver: SliverToBoxAdapter(
                    child: _AppHeaderCard(
                      appName: widget.appName,
                      appVersion: widget.appVersion,
                      packageCount: packages?.length,
                      filteredCount: _query.isEmpty ? null : filtered.length,
                      totalLicenses: totalLicenses,
                    ),
                  ),
                ),
                SliverContent(
                  horizontal: AppMetrics.gutter,
                  bottom: 16,
                  sliver: SliverToBoxAdapter(
                    child: _LicenseSearchField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      focused: _searchFocused,
                      onChanged: _onQueryChanged,
                      onClear: _clearQuery,
                    ),
                  ),
                ),
                if (_error != null)
                  SliverContent(
                    horizontal: AppMetrics.gutter,
                    sliver: SliverToBoxAdapter(
                      child: _StateCard(
                        icon: AppIcons.errorOutline,
                        message: '无法加载开源许可信息',
                        iconColor: context.colors.error,
                      ),
                    ),
                  )
                else if (packages == null)
                  SliverContent(
                    horizontal: AppMetrics.gutter,
                    sliver: SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: s.lime,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  SliverContent(
                    horizontal: AppMetrics.gutter,
                    sliver: SliverToBoxAdapter(
                      child: _StateCard(
                        icon: AppIcons.searchOff,
                        message: _query.isEmpty ? '暂无开源许可条目' : '未找到匹配的开源组件',
                        iconColor: s.textTertiary,
                      ),
                    ),
                  )
                else
                  SliverContent(
                    horizontal: AppMetrics.gutter,
                    sliver: SliverList.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final pkg = filtered[index];
                        return _PackageRow(
                          package: pkg,
                          isFirst: index == 0,
                          isLast: index == filtered.length - 1,
                          onTap: () => _openDetail(pkg),
                        );
                      },
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: shellBottomInset(context) + 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AppHeaderCard extends StatelessWidget {
  const _AppHeaderCard({
    required this.appName,
    this.appVersion,
    this.packageCount,
    this.filteredCount,
    required this.totalLicenses,
  });

  final String appName;
  final String? appVersion;
  final int? packageCount;
  final int? filteredCount;
  final int totalLicenses;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final versionText = appVersion == null || appVersion!.trim().isEmpty
        ? null
        : (appVersion!.startsWith('v') ? appVersion! : 'v$appVersion');

    final countLabel = switch ((packageCount, filteredCount)) {
      (null, _) => '正在整理开源许可…',
      (final total?, final matched?) => '显示 $matched / $total 个开源组件',
      (final total?, null) => '共 $total 个开源组件 · $totalLicenses 份许可',
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(AppMetrics.radiusMd),
        border: Border.all(color: s.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: s.chip,
                borderRadius: BorderRadius.circular(AppMetrics.radiusSm),
              ),
              child: Center(
                child: AppIcon(AppIcons.notes, size: 20, color: s.lime),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          appName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (versionText != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: s.chip,
                            borderRadius: BorderRadius.circular(
                              AppMetrics.radiusPill,
                            ),
                          ),
                          child: Text(
                            versionText,
                            style: context.text.labelSmall?.copyWith(
                              color: s.textSecondary,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    countLabel,
                    style: context.text.bodySmall?.copyWith(
                      color: s.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LicenseSearchField extends StatelessWidget {
  const _LicenseSearchField({
    required this.controller,
    required this.focusNode,
    required this.focused,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool focused;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    const none = InputBorder.none;

    return AnimatedContainer(
      duration: AppMotion.standard,
      curve: AppMotion.enter,
      height: 46,
      padding: const EdgeInsets.only(left: 16, right: 6),
      decoration: BoxDecoration(
        color: focused ? s.cardHover : s.chip,
        borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
        border: Border.all(
          color: focused ? s.lime.withValues(alpha: 0.7) : Colors.transparent,
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          AppIcon(
            AppIcons.search,
            size: 18,
            color: focused ? s.lime : s.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('licenses-search-field'),
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              style: context.text.bodyMedium,
              cursorColor: s.lime,
              decoration: InputDecoration(
                hintText: '筛选组件名称',
                hintMaxLines: 1,
                hintStyle: context.text.bodyMedium?.copyWith(
                  color: s.textTertiary,
                ),
                filled: false,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
                border: none,
                enabledBorder: none,
                focusedBorder: none,
                disabledBorder: none,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) return const SizedBox(width: 8);
              return RoundIconButton(
                key: const ValueKey('licenses-search-clear'),
                icon: AppIcons.close,
                tooltip: '清除筛选',
                size: 34,
                iconSize: 16,
                color: Colors.transparent,
                iconColor: s.textSecondary,
                onPressed: onClear,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PackageRow extends StatelessWidget {
  const _PackageRow({
    required this.package,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
  });

  final _PackageLicenses package;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(AppMetrics.radiusMd) : Radius.zero,
      bottom: isLast ? const Radius.circular(AppMetrics.radiusMd) : Radius.zero,
    );
    final side = BorderSide(color: s.hairline);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: radius,
        border: Border(
          left: side,
          right: side,
          top: isFirst ? side : BorderSide.none,
          bottom: isLast ? side : BorderSide.none,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: isFirst ? 6 : 0, bottom: isLast ? 6 : 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFirst)
              Divider(
                height: 1,
                thickness: 1,
                indent: 18,
                endIndent: 18,
                color: s.hairline,
              ),
            SettingsTile(
              label: package.name,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: s.chip,
                      borderRadius: BorderRadius.circular(
                        AppMetrics.radiusPill,
                      ),
                    ),
                    child: Text(
                      '${package.entries.length} 份许可',
                      style: context.text.labelSmall?.copyWith(
                        color: s.textSecondary,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 18,
                    color: s.textSecondary,
                  ),
                ],
              ),
              onTap: onTap,
            ),
          ],
        ),
      ),
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.icon,
    required this.message,
    required this.iconColor,
  });

  final AppIconData icon;
  final String message;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(AppMetrics.radiusMd),
        border: Border.all(color: s.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 28, color: iconColor),
            const SizedBox(height: 10),
            Text(
              message,
              style: context.text.bodyMedium?.copyWith(color: s.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _LicenseDetailPage extends StatefulWidget {
  const _LicenseDetailPage({required this.package});

  final _PackageLicenses package;

  @override
  State<_LicenseDetailPage> createState() => _LicenseDetailPageState();
}

class _LicenseDetailPageState extends State<_LicenseDetailPage> {
  late final List<List<LicenseParagraph>> _entryParagraphs = [
    for (final entry in widget.package.entries)
      entry.paragraphs.toList(growable: false),
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final top = MediaQuery.paddingOf(context).top;
    final count = _entryParagraphs.length;

    return Scaffold(
      backgroundColor: context.scaffoldBackground,
      body: Column(
        children: [
          SizedBox(height: top),
          ContentBox(
            child: PageHeader(
              title: widget.package.name,
              onBack: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverContent(
                  horizontal: AppMetrics.gutter,
                  top: 6,
                  bottom: 12,
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '共 $count 份开源许可声明',
                        style: context.text.bodySmall?.copyWith(
                          color: s.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
                SliverContent(
                  horizontal: AppMetrics.gutter,
                  sliver: SliverList.separated(
                    itemCount: count,
                    separatorBuilder: (_, _) => const SizedBox(height: 14),
                    itemBuilder: (context, index) => _LicenseEntryCard(
                      index: index,
                      total: count,
                      paragraphs: _entryParagraphs[index],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(height: shellBottomInset(context) + 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LicenseEntryCard extends StatelessWidget {
  const _LicenseEntryCard({
    required this.index,
    required this.total,
    required this.paragraphs,
  });

  final int index;
  final int total;
  final List<LicenseParagraph> paragraphs;

  @override
  Widget build(BuildContext context) {
    final s = context.surfaces;
    final bodyStyle = context.text.bodyMedium?.copyWith(
      color: context.colors.onSurface.withValues(alpha: 0.88),
      height: 1.65,
    );
    final headingStyle = context.text.titleSmall?.copyWith(
      color: context.colors.onSurface,
      fontWeight: FontWeight.w600,
      height: 1.5,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(AppMetrics.radiusMd),
        border: Border.all(color: s.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (total > 1) ...[
              Text(
                '许可 #${index + 1}',
                style: context.text.labelMedium?.copyWith(
                  color: s.textTertiary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Divider(height: 1, thickness: 1, color: s.hairline),
              const SizedBox(height: 14),
            ],
            for (var i = 0; i < paragraphs.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _buildParagraph(paragraphs[i], bodyStyle, headingStyle),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildParagraph(
    LicenseParagraph paragraph,
    TextStyle? bodyStyle,
    TextStyle? headingStyle,
  ) {
    if (paragraph.indent == LicenseParagraph.centeredIndent) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SelectableText(
          paragraph.text,
          textAlign: TextAlign.center,
          style: headingStyle,
        ),
      );
    }

    final indent = paragraph.indent > 0 ? paragraph.indent * 16.0 : 0.0;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: SelectableText(paragraph.text, style: bodyStyle),
    );
  }
}
