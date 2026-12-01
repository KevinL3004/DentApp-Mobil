import 'package:go_router/go_router.dart';

import '../../features/agenda/presentation/agenda_page.dart';

final appRouter = GoRouter(
  initialLocation: '/agenda',
  routes: [
    GoRoute(path: '/agenda', builder: (_, __) => const AgendaPage()),
  ],
);
