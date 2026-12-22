abstract class AppRoutes {
  static const String splash = '/splash';
  static const String welcome = '/welcome';

  static const String login = '/auth/login';
  static const String register = '/auth/register';
  static const String profileSelection = '/auth/profile-selection';
  static const String forgotPassword = '/auth/forgot-password';
  static const String resetPassword = '/auth/reset-password';
  static const String emailConfirmed = '/auth/email-confirmed';

  static const String home = '/home';
  static const String assistant = '/assistant';
  // Destinos exclusivos de la interfaz administrativa.
  static const String adminHome = '/admin';
  static const String adminUsers = '/admin/users';
  static const String adminProducts = '/admin/products';
  static const String adminCategories = '/admin/categories';
  static const String adminProducerPreview = '/admin/vista-productor';
  static const String adminReports = '/admin/reportes';

  static String adminPreviewProduct(String id) =>
      '$adminProducerPreview/productos/${Uri.encodeComponent(id)}';

  static const String products = '/products';
  static const String productDetail = '/products/:id';
  static const String productCreate = '/products/create';

  static const String map = '/map';

  static const String chatList = '/chat';
  static const String contactRequests = '/chat/requests';
  static const String chatRoom = '/chat/:roomId';
  static const String publicProducerProfile = '/producer/:producerId';

  static const String profile = '/profile';
  static const String publicLocation = '/profile/public-location';
  static const String producerRoutes = '/profile/recorridos';
  static const String producerReports = '/profile/reportes';
  static const String visitRequests = '/profile/visitas';
  static const String frequentPoints = '$producerRoutes/puntos-frecuentes';
  static const String journeyPlanner = '$producerRoutes/crear';
  static const String newFrequentPoint = '$producerRoutes/nuevo-punto';
  static const String profileOrders = '/profile/orders';
  static const String profileOrderChat = '$profileOrders/chat/:roomId';
  static const String profileFavorites = '/profile/favorites';
  static const String profileData = '/profile/data';
  static const String profileNotifications = '/profile/notifications';
  static const String profileSecurity = '/profile/security';
  static const String profileSupport = '/profile/support';
}
