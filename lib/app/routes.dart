class AppRoutes {
  static const String splash = '/';
  static const String login = '/login';
  static const String register = '/register';
  static const String customerDashboard = '/customer';
  static const String cashierDashboard = '/cashier';
  static const String productionDashboard = '/production';

  static const Set<String> protectedRoutes = {
    customerDashboard,
    cashierDashboard,
    productionDashboard,
  };

  static bool isProtected(String location) {
    return protectedRoutes.contains(location);
  }

  static String dashboardForRole(String role) {
    switch (role) {
      case 'production_staff':
        return productionDashboard;
      case 'cashier':
        return cashierDashboard;
      case 'customer':
        return customerDashboard;
      default:
        return login;
    }
  }
}
