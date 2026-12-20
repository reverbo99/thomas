import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/account/account_page.dart';
import '../../features/home/home_page.dart';
import '../../features/mine/trips_page.dart';
import '../../features/special_hire/browse_page.dart';
import '../../features/special_hire/trips/trips_page.dart' as hire_trips;
import '../auth/session_controller.dart';
import '../strings.dart';

/// Bottom-navigation shell with Home, Trips, Special Hire and Account tabs.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  static const int homeTab = 0;
  static const int tripsTab = 1;
  static const int specialHireTab = 2;
  static const int accountTab = 3;

  static final ValueNotifier<int> tabRequests = ValueNotifier<int>(0);

  /// Requests a tab switch from anywhere in the app.
  static void requestTab(int index) {
    tabRequests.value = index;
  }

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = MainShell.homeTab;

  @override
  void initState() {
    super.initState();
    MainShell.tabRequests.addListener(_onTabRequest);
    MainShellBridge.onRequestTab = _applyTab;
  }

  @override
  void dispose() {
    MainShell.tabRequests.removeListener(_onTabRequest);
    if (MainShellBridge.onRequestTab == _applyTab) {
      MainShellBridge.onRequestTab = null;
    }
    super.dispose();
  }

  void _onTabRequest() => _applyTab(MainShell.tabRequests.value);

  void _applyTab(int index) {
    if (!mounted) return;
    if (index < 0 || index > MainShell.accountTab) return;
    if (_index == index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          HomePage(),
          TripsTab(),
          _SpecialHireTab(),
          AccountPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: AppStrings.homeTab,
          ),
          NavigationDestination(
            icon: const Icon(Icons.confirmation_number_outlined),
            selectedIcon: const Icon(Icons.confirmation_number_rounded),
            label: AppStrings.tripsTabClient,
          ),
          NavigationDestination(
            icon: const Icon(Icons.airport_shuttle_outlined),
            selectedIcon: const Icon(Icons.airport_shuttle_rounded),
            label: AppStrings.specialHireTab,
          ),
          NavigationDestination(
            icon: session.isLoggedIn
                ? const Icon(Icons.person_rounded)
                : const Icon(Icons.person_outline_rounded),
            label: AppStrings.accountTab,
          ),
        ],
      ),
    );
  }
}

class _SpecialHireTab extends StatelessWidget {
  const _SpecialHireTab();

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    return Stack(
      children: [
        const BrowsePage(),
        if (session.isLoggedIn)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              heroTag: 'hire_trips_fab',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const hire_trips.TripsPage(),
                  ),
                );
              },
              icon: const Icon(Icons.luggage_rounded),
              label: const Text('My hire trips'),
            ),
          ),
      ],
    );
  }
}
