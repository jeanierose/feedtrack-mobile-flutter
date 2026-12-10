import 'package:flutter/material.dart';

import 'theme.dart';

class DashboardRefresh extends StatelessWidget {
  const DashboardRefresh({
    required this.onRefresh,
    required this.child,
    super.key,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: AppTheme.blackForest,
    onRefresh: onRefresh,
    child: child,
  );
}
