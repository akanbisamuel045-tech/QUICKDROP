import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:quickdrop/core/app_theme.dart';
import 'package:quickdrop/data/datasources/platform_permission_service.dart';
import 'package:quickdrop/presentation/providers/app_lifecycle_coordinator.dart';
import 'package:quickdrop/presentation/providers/discovery_provider.dart';
import 'package:quickdrop/presentation/providers/receiver_provider.dart';
import 'package:quickdrop/presentation/providers/sender_provider.dart';
import 'package:quickdrop/presentation/providers/settings_provider.dart';
import 'package:quickdrop/presentation/screens/receiver_screen.dart';
import 'package:quickdrop/presentation/screens/sender_screen.dart';
import 'package:quickdrop/presentation/screens/settings_screen.dart';
import 'package:quickdrop/presentation/widgets/macos_sidebar.dart';

/// Responsive navigation shell switching between Send and Receive views
/// with platform-aware desktop keyboard shortcuts.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final GlobalKey<SenderScreenState> _senderKey = GlobalKey<SenderScreenState>();
  int _selectedIndex = 0;
  AppLifecycleCoordinator? _coordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _coordinator?.requestPermissions();

      SettingsProvider? settings;
      try {
        settings = context.read<SettingsProvider>();
      } on ProviderNotFoundException {
        settings = null;
      }

      if (settings != null) {
        await settings.initialize();
        if (!mounted) return;
        if (settings.autoStartReceiving) {
          await context.read<ReceiverProvider>().startReceiving();
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final coordinator = context.read<AppLifecycleCoordinator>();
    if (!identical(_coordinator, coordinator)) {
      if (_coordinator != null) {
        WidgetsBinding.instance.removeObserver(_coordinator!);
      }
      _coordinator = coordinator;
      WidgetsBinding.instance.addObserver(coordinator);
    }
  }

  @override
  void dispose() {
    if (_coordinator != null) {
      WidgetsBinding.instance.removeObserver(_coordinator!);
      _coordinator = null;
    }
    super.dispose();
  }

  Widget _buildReceiveIcon({
    required bool selected,
    required int pendingCount,
    bool ios = false,
  }) {
    final icon = Icon(
      ios
          ? (selected
              ? CupertinoIcons.arrow_down_circle_fill
              : CupertinoIcons.arrow_down_circle)
          : (selected ? Icons.download : Icons.download_outlined),
    );
    if (pendingCount <= 0) return icon;

    if (ios) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          icon,
          Positioned(
            top: -4,
            right: -9,
            child: Container(
              constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: const BoxDecoration(
                color: Color(0xFFFF3B30),
                shape: BoxShape.rectangle,
                borderRadius: BorderRadius.all(Radius.circular(9)),
              ),
              alignment: Alignment.center,
              child: Text(
                '$pendingCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Badge(
      label: Text('$pendingCount'),
      child: icon,
    );
  }

  Widget _buildPermissionBanner(
    BuildContext context,
    PermissionCheckResult status,
    AppLifecycleCoordinator coordinator,
  ) {
    final ios = isIosStyle(context);
    final colorScheme = Theme.of(context).colorScheme;
    final message =
        status.message ??
        'Network permission is required to discover nearby devices.';

    return Material(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              ios ? CupertinoIcons.wifi_slash : Icons.wifi_off,
              color: colorScheme.onErrorContainer,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed:
                  status.isPermanentlyDenied
                      ? coordinator.openSettings
                      : coordinator.requestPermissions,
              child: Text(
                status.isPermanentlyDenied
                    ? 'Open Settings'
                    : 'Grant Permission',
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingCount = context.select<ReceiverProvider, int>(
      (provider) => provider.pendingCount,
    );
    final isReceiving = context.select<ReceiverProvider, bool>(
      (provider) => provider.isReceiving,
    );
    final localDeviceName = context.select<ReceiverProvider, String>(
      (provider) => provider.localDevice.name,
    );
    final localIpAddress = context.select<ReceiverProvider, String?>(
      (provider) => provider.localIpAddress,
    );
    final permissionStatus =
        context.select<AppLifecycleCoordinator, PermissionCheckResult?>(
          (coordinator) => coordinator.permissionStatus,
        );
    final coordinator = context.read<AppLifecycleCoordinator>();
    final discovery = context.read<DiscoveryProvider>();
    final sender = context.read<SenderProvider>();
    final macOs = isMacOsStyle(context);
    final ios = isIosStyle(context);
    final isMacOS =
        macOs || (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS);

    final tabs = IndexedStack(
      index: _selectedIndex,
      children: [
        SenderScreen(key: _senderKey),
        const ReceiverScreen(),
        const SettingsScreen(),
      ],
    );

    final content =
        permissionStatus != null && !permissionStatus.isGranted
            ? Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: _buildPermissionBanner(
                    context,
                    permissionStatus,
                    coordinator,
                  ),
                ),
                Expanded(child: tabs),
              ],
            )
            : tabs;

    final Widget shell;
    if (ios) {
      final palette = IosPalette.of(context);
      shell = Scaffold(
        body: content,
        bottomNavigationBar: CupertinoTabBar(
          currentIndex: _selectedIndex,
          onTap: (index) {
            setState(() => _selectedIndex = index);
          },
          backgroundColor: palette.barBackground,
          activeColor: palette.accent,
          inactiveColor: palette.textSecondary,
          border: Border(
            top: BorderSide(color: palette.hairline, width: 0.5),
          ),
          items: [
            const BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.paperplane),
              activeIcon: Icon(CupertinoIcons.paperplane_fill),
              label: 'Send',
            ),
            BottomNavigationBarItem(
              icon: _buildReceiveIcon(
                selected: false,
                pendingCount: pendingCount,
                ios: true,
              ),
              activeIcon: _buildReceiveIcon(
                selected: true,
                pendingCount: pendingCount,
                ios: true,
              ),
              label: 'Receive',
            ),
            const BottomNavigationBarItem(
              icon: Icon(CupertinoIcons.gear),
              activeIcon: Icon(CupertinoIcons.gear_solid),
              label: 'Settings',
            ),
          ],
        ),
      );
    } else if (macOs) {
      shell = Scaffold(
        body: Row(
          children: [
            MacOsSidebar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (index) {
                setState(() => _selectedIndex = index);
              },
              pendingCount: pendingCount,
              isReceiving: isReceiving,
              deviceName: localDeviceName,
              localIpAddress: localIpAddress,
            ),
            const VerticalDivider(width: 1, thickness: 0.75),
            Expanded(child: content),
          ],
        ),
      );
    } else {
      shell = LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 600;
          if (isWide) {
            return Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: (index) {
                      setState(() => _selectedIndex = index);
                    },
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      const NavigationRailDestination(
                        icon: Icon(Icons.upload_outlined),
                        selectedIcon: Icon(Icons.upload),
                        label: Text('Send'),
                      ),
                      NavigationRailDestination(
                        icon: _buildReceiveIcon(
                          selected: false,
                          pendingCount: pendingCount,
                        ),
                        selectedIcon: _buildReceiveIcon(
                          selected: true,
                          pendingCount: pendingCount,
                        ),
                        label: const Text('Receive'),
                      ),
                      const NavigationRailDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings),
                        label: Text('Settings'),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              ),
            );
          }

          return Scaffold(
            body: content,
            bottomNavigationBar: NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (index) {
                setState(() => _selectedIndex = index);
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.upload_outlined),
                  selectedIcon: Icon(Icons.upload),
                  label: 'Send',
                ),
                NavigationDestination(
                  icon: _buildReceiveIcon(
                    selected: false,
                    pendingCount: pendingCount,
                  ),
                  selectedIcon: _buildReceiveIcon(
                    selected: true,
                    pendingCount: pendingCount,
                  ),
                  label: 'Receive',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: 'Settings',
                ),
              ],
            ),
          );
        },
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        SingleActivator(
          LogicalKeyboardKey.digit1,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          setState(() => _selectedIndex = 0);
        },
        SingleActivator(
          LogicalKeyboardKey.digit2,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          setState(() => _selectedIndex = 1);
        },
        SingleActivator(
          LogicalKeyboardKey.digit3,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          setState(() => _selectedIndex = 2);
        },
        SingleActivator(
          LogicalKeyboardKey.keyR,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          discovery.refresh();
        },
        const SingleActivator(LogicalKeyboardKey.f5): () {
          discovery.refresh();
        },
        SingleActivator(
          LogicalKeyboardKey.keyO,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          if (_selectedIndex == 0) {
            sender.addFiles();
          }
        },
        SingleActivator(
          LogicalKeyboardKey.keyO,
          meta: isMacOS,
          control: !isMacOS,
          shift: true,
        ): () {
          if (_selectedIndex == 0) {
            sender.addFolder();
          }
        },
        SingleActivator(
          LogicalKeyboardKey.enter,
          meta: isMacOS,
          control: !isMacOS,
        ): () {
          if (_selectedIndex == 0 && sender.canSend) {
            _senderKey.currentState?.triggerSend();
          }
        },
      },
      child: Focus(autofocus: true, child: shell),
    );
  }
}
