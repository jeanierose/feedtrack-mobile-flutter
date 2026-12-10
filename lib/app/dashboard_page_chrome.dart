import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../offline/offline_sync.dart';
import '../offline/offline_widgets.dart';
import 'theme.dart';

class DashboardIdentityHeader extends StatelessWidget
    implements PreferredSizeWidget {
  const DashboardIdentityHeader({
    required this.identity,
    this.subtitle,
    this.avatar,
    this.actions = const [],
    this.textScale = 1,
    super.key,
  });

  final String identity;
  final String? subtitle;
  final Widget? avatar;
  final List<Widget> actions;
  final double textScale;

  @override
  Size get preferredSize =>
      Size.fromHeight(64 + (textScale.clamp(1.0, 2.0) - 1) * 28);

  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    backgroundColor: AppTheme.blackForest,
    foregroundColor: AppTheme.white,
    scrolledUnderElevation: 0,
    toolbarHeight: preferredSize.height,
    titleSpacing: 16,
    title: Row(
      children: [
        avatar ??
            const CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white24,
              foregroundColor: AppTheme.white,
              child: Icon(Icons.person_outline, size: 20),
            ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                identity,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle case final label?)
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
            ],
          ),
        ),
      ],
    ),
    actions: actions,
    actionsPadding: const EdgeInsets.only(right: 8),
  );
}

class DashboardPageTitle extends StatelessWidget {
  const DashboardPageTitle({required this.title, this.action, super.key});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppTheme.pageInset),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppTheme.darkTeal,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          if (action case final pageAction?)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width / 2,
              ),
              child: pageAction,
            ),
        ],
      ),
    ),
  );
}

/// Opens the existing queue and retry controls for cashier and customer.
class DashboardSyncCenterAction extends StatelessWidget {
  const DashboardSyncCenterAction({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<OfflineSync?>();
    if (sync == null || sync.reads.scope == null) {
      return const SizedBox.shrink();
    }
    final outstanding = sync.operations
        .where((operation) => operation.status != OfflineStatus.synced)
        .length;
    return IconButton(
      tooltip: outstanding == 0 ? 'Sync Center' : 'Sync center ($outstanding)',
      onPressed: () => showSyncCenter(context, sync),
      icon: sync.busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Badge(
              isLabelVisible: outstanding > 0,
              label: Text('$outstanding'),
              child: const Icon(Icons.sync),
            ),
    );
  }
}

class DashboardSectionTitle extends StatelessWidget {
  const DashboardSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      title,
      style: const TextStyle(
        color: AppTheme.darkTeal,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
