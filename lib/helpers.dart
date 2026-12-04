// Dart SDK imports
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

// App imports
import 'package:mill_road_winter_fair_app/about_the_fair.dart';
import 'package:mill_road_winter_fair_app/android_nav_bar_detector.dart';
import 'package:mill_road_winter_fair_app/dependencies/date_time_provider.dart';
import 'package:mill_road_winter_fair_app/dependencies/launch_url_provider.dart';
import 'package:mill_road_winter_fair_app/firebase_analytics.dart';
import 'package:mill_road_winter_fair_app/globals.dart';
import 'package:mill_road_winter_fair_app/important_info_page.dart';
import 'package:mill_road_winter_fair_app/main_alerting.dart';
import 'package:mill_road_winter_fair_app/settings_page.dart';
import 'package:mill_road_winter_fair_app/welcome_screen.dart';

// Third-party imports
import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart' as intl;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timezone/timezone.dart' as tz;

OverlayEntry? _miniPopupOverlayEntry; // widget that floats over a given widget as a 'tooltip'
Timer? _miniPopupTimer; // times how long the above stays on screen
Route? listingDetailsDialogRoute; // to keep track of dialog so it can be closed if needed. This will move to main if we enter the app from an alert

class FairScaffold extends StatelessWidget {
  static const navigationBarHeight = 62.0;
  static const homeButtonSize = 68.0;
  static const homeButtonOffset = 20.0;

  const FairScaffold({
    super.key,
    required this.appBarTitle,
    required this.body,
    this.appBarActions = const [],
    required this.currentTab,
    required this.onTabSelected,
    required this.analyticsService,
    this.allowBack,
  });
  final String appBarTitle;
  final Widget body;
  final List<Widget> appBarActions;
  final int currentTab;
  final ValueChanged<int> onTabSelected;
  final AnalyticsService analyticsService;
  final bool? allowBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SafeArea(
        top: false,
        left: false,
        right: false,
        bottom: Platform.isAndroid && isNavBarVisible(context),
        child: Scaffold(
          backgroundColor: colorScheme.surfaceDim,
          appBar: AppBar(
            titleSpacing: 0,
            leadingWidth: 44,
            leading: (allowBack ?? false)
                ? BackButton(onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('back');
                    Navigator.maybePop(context);
                  })
                : Builder(
                    builder: (context) => IconButton(
                      tooltip: 'Open navigation menu',
                      icon: const Icon(Icons.menu),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        analyticsService.logButtonTapped('drawer_open');
                        Scaffold.of(context).openDrawer();
                      },
                    ),
                  ),
            title: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(appBarTitle, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ),
            centerTitle: false,
            actions: appBarActions.map((a) => SizedBox(width: 42, child: a)).toList(),
            actionsPadding: const EdgeInsets.only(right: 2), // to stop highlight hitting screen edge
          ),
          body: body,
          drawer: fairDrawer(context, analyticsService: analyticsService),
          floatingActionButtonLocation: const CenterDockedWithOffset(dyOffset: homeButtonOffset),
          floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
          resizeToAvoidBottomInset: false,
          floatingActionButton: (allowBack ?? false) ? null : SizedBox(
            width: homeButtonSize,
            height: homeButtonSize,
            child: Semantics(
              selected: currentTab == 0,
              child: FloatingActionButton(
                key: const ValueKey('home-navigation-button'),
                heroTag: null,
                tooltip: 'Home',
                elevation: 4,
                backgroundColor: colorScheme.primary,
                shape: const CircleBorder(),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  analyticsService.logButtonTapped('navigation_home');
                  onTabSelected(0);
                },
                child: Image.asset('assets/icons/iconTransparent.png', width: 40, height: 40, 
                    color: (currentTab == 0) ? theme.bottomNavigationBarTheme.selectedItemColor : theme.bottomNavigationBarTheme.unselectedItemColor),
              ),
            ),
          ),
          bottomNavigationBar: (allowBack ?? false) ? null : BottomAppBar(
            key: const ValueKey('navigation-bar-surface'),
            height: navigationBarHeight,
            padding: const EdgeInsets.only(right: 6), // to stop Favourites hitting edge
            elevation: 0,
            color: colorScheme.primary,
            surfaceTintColor: Colors.transparent,
            shape: const CircularNotchedRectangle(),
            notchMargin: 4,
            clipBehavior: Clip.antiAlias,
            child: fairBottomNavigationBar(currentTab, onTabSelected, theme, analyticsService: analyticsService),
          ),
        ));
  }
}

// We typically use this for toasts as it not in the centre of the screen, but also avoids the navbar
void showInfoToast(BuildContext context, String message, {bool? isError}) {
  final theme = Theme.of(context);
  final colours = theme.colorScheme;
  final toast = FToast().init(context);
  final theDuration = (message.length / 25).toInt() + 2;
  // Replace stale feedback when filters change rapidly.
  debugPrint('${message.length}');
  toast.removeQueuedCustomToasts();
  toast.showToast(
    ignorePointer: true,
    toastDuration: Duration(seconds: theDuration),
    positionedToastBuilder: (context, child, gravity) {
      final media = MediaQuery.of(context);
      const navigationHeight = FairScaffold.navigationBarHeight +
          FairScaffold.homeButtonSize / 2 - FairScaffold.homeButtonOffset;
      return Positioned(
        bottom: max(media.padding.bottom + navigationHeight, media.viewInsets.bottom) + 16,
        left: 24,
        right: 24,
        child: child,
      );
    },
    child: Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('filter-toast'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: (isError ?? false) ? colours.error : colours.primary,
          borderRadius: BorderRadius.circular(theme.platform == TargetPlatform.iOS ? 10 : 40),
        ),
        child: Text(message, textAlign: TextAlign.center,
            style: TextStyle(color: (isError ?? false) ? colours.onError : Colors.white, fontSize: 16)),
      ),
    ),
  );
}

BottomNavigationBar fairBottomNavigationBar(int index, ValueChanged<int> onTabSelected, ThemeData theme, {required AnalyticsService analyticsService}) {
  // Visual order differs from the stable page indices used throughout the app.
  const tabOrder = [1, 2, 0, 3, 4];
  return BottomNavigationBar(
    backgroundColor: Colors.transparent,
    type: BottomNavigationBarType.fixed,
    showUnselectedLabels: true,
    elevation: 0,
    currentIndex: tabOrder.indexOf(index),
    selectedFontSize: 13,
    unselectedFontSize: 13,
    iconSize: 30,
    selectedItemColor: theme.bottomNavigationBarTheme.selectedItemColor,
    unselectedItemColor: theme.bottomNavigationBarTheme.unselectedItemColor,
    selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold),
    onTap: (selectedIndex) {
      HapticFeedback.selectionClick();
      analyticsService.logButtonTapped('navigation_${const ['map', 'timetable', 'home', 'listings', 'favourites'][selectedIndex]}');
      onTabSelected.call(tabOrder[selectedIndex]);
    },
    items: const [
      BottomNavigationBarItem(icon: Icon(Icons.map), label: "Map"),
      BottomNavigationBarItem(icon: Icon(Icons.watch_later), label: "Timetable"),
      BottomNavigationBarItem(icon: SizedBox(width: 30, height: 30), label: ""),
      BottomNavigationBarItem(icon: Icon(Icons.ballot), label: "Listings"),
      BottomNavigationBarItem(icon: Icon(Icons.favorite), label: "Favourites"),
    ],
  );
}

Drawer fairDrawer(BuildContext context, {required AnalyticsService analyticsService}) {
  final colorScheme = Theme.of(context).colorScheme;
  final menuStyle = const TextStyle(fontWeight: FontWeight.bold, color: Colors.white);
  return Drawer(
    child: Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: AlignmentGeometry.center, end: AlignmentGeometry.bottomCenter,
        colors: [colorScheme.primary, colorScheme.secondary])
      ),
      child: Column(
        spacing: 0,
        children: <Widget>[
          Expanded(
            flex: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height - 380),
              child: Theme( // only way to get rid of bottom side on a DrawerHeader
                data: Theme.of(context).copyWith(dividerTheme: const DividerThemeData(color: Colors.transparent, thickness: 0, space: 0)),
                child: DrawerHeader(
                  decoration: BoxDecoration(border: Border.all(color: Colors.transparent)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(flex: 4, child: Container()),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Image.asset('assets/MRWF26_leaflet_banner.png', fit: BoxFit.contain),
                      ),
                      Expanded(flex: 2, child: Container()),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(' $fairDateTimes', style: TextStyle(color: colorScheme.tertiaryFixed, fontSize: 14, fontWeight: FontWeight.bold)),
                      ),
                      Expanded(flex: 2, child: Container())
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(flex: 0, child: Divider(color: colorScheme.tertiaryFixed, indent: 16, endIndent: 16, thickness: 2)),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.info, color: Colors.white),
              title: Text('About the Fair', style: menuStyle, overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_about_fair');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                Navigator.push(navigatorContext,
                    MaterialPageRoute(
                        builder: (context) => AboutTheFairPage(
                              analyticsService: analyticsService,
                        ),
                    ),
                );
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.warning, color: Colors.white),
              title: Text('Important information', style: menuStyle, overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_important_information');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                Navigator.push(
                    navigatorContext,
                    MaterialPageRoute(
                        builder: (context) => ImportantInfoPage(
                              analyticsService: analyticsService,
                        ),
                    ),
                );
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.public, color: Colors.white),
              title: Text('Visit our website', style: menuStyle, overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_website');
                Navigator.pop(context);
                context.read<UrlLauncher>().open(Uri.parse('https://www.millroadwinterfair.org/'));
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.email, color: Colors.white),
              title: Text('Contact us', style: menuStyle),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_contact');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                showDialog(
                  context: navigatorContext,
                  builder: (BuildContext context) {
                    return contactUsDialog(context, analyticsService: analyticsService);
                  },
                );
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.volunteer_activism, color: Colors.white),
              title: Text('Donate to the Fair', style: menuStyle, overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_donate');
                Navigator.pop(context);
                context.read<UrlLauncher>().open(Uri.parse('https://www.justgiving.com/crowdfunding/millroad-winterfair'));
              },
            ),
          ),
          Expanded(
            // needed as Expanded() is relative and this needs a fixed space on larger screens
            flex: max(((MediaQuery.of(context).size.height.toInt() - 500) / 30).toInt(), 1),
            child: const SizedBox.expand(),
          ),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  tooltip: 'Open Mill Road Winter Fair on Facebook',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('drawer_facebook');
                    Navigator.pop(context);
                    context.read<UrlLauncher>().open(Uri.parse('https://www.facebook.com/MillRoadWinterFair/'));
                  },
                  constraints: const BoxConstraints(minWidth: 50, minHeight: 50),
                  padding: EdgeInsets.zero,
                  icon: FaIcon(FontAwesomeIcons.squareFacebook, size: 40, color: colorScheme.tertiaryFixed),
                ),
                IconButton(
                  tooltip: 'Open Mill Road Winter Fair on X',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('drawer_x');
                    Navigator.pop(context);
                    context.read<UrlLauncher>().open(Uri.parse('https://x.com/millroadfair'));
                  },
                  constraints: const BoxConstraints(minWidth: 50, minHeight: 50),
                  padding: EdgeInsets.zero,
                  icon: FaIcon(FontAwesomeIcons.squareXTwitter, size: 40, color: colorScheme.tertiaryFixed),
                ),
                IconButton(
                  tooltip: 'Open Mill Road Winter Fair on Instagram',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('drawer_instagram');
                    Navigator.pop(context);
                    context.read<UrlLauncher>().open(Uri.parse('https://www.instagram.com/millroadwinterfair/'));
                  },
                  constraints: const BoxConstraints(minWidth: 50, minHeight: 50),
                  padding: EdgeInsets.zero,
                  icon: FaIcon(FontAwesomeIcons.squareInstagram, size: 40, color: colorScheme.tertiaryFixed),
                ),
                IconButton(
                  tooltip: 'Open Mill Road Winter Fair on LinkedIn',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('drawer_linkedin');
                    Navigator.pop(context);
                    context.read<UrlLauncher>().open(Uri.parse('https://www.linkedin.com/company/mill-road-winter-fair/'));
                  },
                  constraints: const BoxConstraints(minWidth: 50, minHeight: 50),
                  padding: EdgeInsets.zero,
                  icon: FaIcon(FontAwesomeIcons.linkedin, size: 40, color: colorScheme.tertiaryFixed),
                ),
                IconButton(
                  tooltip: 'Open Mill Road Winter Fair on Flickr',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    analyticsService.logButtonTapped('drawer_flickr');
                    Navigator.pop(context);
                    context.read<UrlLauncher>().open(Uri.parse('https://www.flickr.com/people/millroadwinterfair/'));
                  },
                  constraints: const BoxConstraints(minWidth: 50, minHeight: 50),
                  padding: EdgeInsets.zero,
                  icon: FaIcon(FontAwesomeIcons.flickr, size: 40, color: colorScheme.tertiaryFixed),
                ),
              ],
            ),
          ),
          const Expanded(
            flex: 2,
            child: SizedBox.expand(),
          ),
          Expanded(
            flex: 0,
            child: Divider(color: colorScheme.tertiaryFixed, indent: 16, endIndent: 16, thickness: 2),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_settings');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                Navigator.push(
                    navigatorContext,
                    MaterialPageRoute(
                        builder: (context) => SettingsPage(
                              analyticsService: analyticsService,
                        ),
                    ),
                );
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('App guide', style: TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_app_guide');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                Navigator.push(
                    navigatorContext,
                    MaterialPageRoute(
                        builder: (context) => WelcomeScreen(
                              analyticsService: analyticsService,
                              onFinished: () => Navigator.pop(context),
                        ),
                    ),
                );
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: Icon((Platform.isIOS) ? Icons.ios_share : Icons.share),
              title: const Text('Share this app', style: TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                analyticsService.logButtonTapped('share_this_app');
                displayAppShareDialog(navigatorContext, analyticsService: analyticsService);
              },
            ),
          ),
          Expanded(
            flex: 4,
            child: ListTile(
              leading: const Icon(Icons.info),
              title: const Text('About this app', style: TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
              onTap: () {
                HapticFeedback.lightImpact();
                analyticsService.logButtonTapped('drawer_about_app');
                final navigatorContext = Navigator.of(context).context; // parent context (above the drawer)
                Navigator.pop(context);
                aboutDialog(navigatorContext, analyticsService: analyticsService);
              },
            ),
          ),
          const Expanded(
            flex: 2,
            child: SizedBox(height: 20),
          ),
        ],
      ),
    ),
  );
}

void displayAppShareDialog(BuildContext itemContext, {required AnalyticsService analyticsService}) async {
  final colorScheme = Theme.of(itemContext).colorScheme;

  await showDialog(
    context: itemContext,
    builder: (dialogContext) {
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 24), // margin from screen edges
        shape: RoundedRectangleBorder(side: BorderSide(color: colorScheme.onSecondary, width: 0.5), borderRadius: BorderRadius.circular(12)),
        backgroundColor: colorScheme.surfaceContainerLowest,
        shadowColor: colorScheme.surfaceDim,
        elevation: 3,
        child: Scrollbar(
          thumbVisibility: Platform.isIOS ? false : true,
          child: SingleChildScrollView(
            primary: true,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(style: TextStyle(fontSize: 15.0, fontWeight: FontWeight.bold), 'Share this app'),
                  const Text(style: TextStyle(fontSize: 14.0), 'This QR code links to a web page allowing someone to install the iOS or Android version of this app.'),
                  const Text(style: TextStyle(fontSize: 14.0), 'Or tap ‘Share via message’ to send this link on to them via your choice of messaging app.'),
                  Align(
                      alignment: AlignmentGeometry.center,
                      child: Image.asset('assets/www.millroadwinterfair.org_mrwf-app.QR.png', width: 150, height: 150, semanticLabel: 'QR code to install the Mill Road Winter Fair app')),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            analyticsService.logButtonTapped('share_app_share');
                            Navigator.of(dialogContext).pop();
                            shareApp(itemContext, 'I’m sharing the Mill Road Winter Fair app with you. Get it here for iOS and Android https://www.millroadwinterfair.org/mrwf-app/');
                          },
                          child: Text('Share via message', style: TextStyle(color: Theme.of(itemContext).colorScheme.tertiary)),
                        ),
                        TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            analyticsService.logButtonTapped('share_app_close');
                            Navigator.of(dialogContext).pop();
                          },
                          child: Text('Close', style: TextStyle(color: Theme.of(itemContext).colorScheme.tertiary)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class CenterDockedWithOffset extends FloatingActionButtonLocation {
  final double dyOffset; // positive = lower

  const CenterDockedWithOffset({required this.dyOffset});

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final base = FloatingActionButtonLocation.centerDocked
        .getOffset(scaffoldGeometry);
    return Offset(base.dx, base.dy + dyOffset);
  }
}

void shareApp(BuildContext context, String msgText) async {
  final params = ShareParams(
    text: msgText,
    title: 'Share the app',
    //uri: Uri.parse('https://www.millroadwinterfair.org/mrwf-app/'), // can't have this and text
  );
  try {
    await SharePlus.instance.share(params);
  } catch (e) {
    debugPrint('shareApp error launching SharePlus::\n$e');
    if (context.mounted) {
      Fluttertoast.showToast(
        msg: 'Couldn’t launch share sheet. Please try again later',
        gravity: ToastGravity.CENTER,
        backgroundColor: Theme.of(context).colorScheme.primary,
        textColor: Colors.white,
        fontSize: 16,
        toastLength: Toast.LENGTH_LONG,
        timeInSecForIosWeb: 4,
      );
    }
  }
}

void aboutDialog(BuildContext context, {required AnalyticsService analyticsService}) async {
  // fallback
  PackageInfo packageInfo = PackageInfo(
    appName: 'Unknown',
    packageName: 'Unknown',
    version: 'Unknown',
    buildNumber: 'Unknown',
    buildSignature: 'Unknown',
    installerStore: 'Unknown',
  );
  try {
    packageInfo = await PackageInfo.fromPlatform().timeout(const Duration(milliseconds: 200), onTimeout: () => packageInfo);
  } catch (e) {
    debugPrint('aboutDialog: couldn’t get PackageInfo.fromPlatform:\n$e');
  }

  if (!context.mounted) return;

  final inflater = (MediaQuery.of(context).size.height.toInt() - 600).clamp(0, 250) / 50;
  final colorScheme = Theme.of(context).colorScheme;
  final textStyle = TextStyle(fontSize: 13.0 + inflater / 3, color: colorScheme.onSecondary);
  final linkStyle = TextStyle(fontSize: 12.5 + inflater / 3, decoration: TextDecoration.underline, decorationColor: colorScheme.tertiary, color: colorScheme.tertiary);
  final ScrollController aboutDialogScrollController = ScrollController();

  if (context.mounted) {
    await showDialog(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: EdgeInsets.all(4.0 + inflater * 2),
          child: LayoutBuilder(builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.clamp(350.0, 400.0);
            return Container(
                constraints: BoxConstraints(maxWidth: maxWidth),
                padding: EdgeInsets.fromLTRB(16.0 + inflater * 2, 20, 10, 6),
                child: Scrollbar(
                  controller: aboutDialogScrollController,
                  thumbVisibility: Platform.isIOS ? false : true, // iOS has its own scrollbar style
                  thickness: 4,
                  radius: const Radius.circular(8),
                  child: SingleChildScrollView(
                    controller: aboutDialogScrollController,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -4 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6.0), child: Image.asset('assets/icons/icon.png', width: 28, fit: BoxFit.contain)),
                        title: Text(fairName, style: textStyle.copyWith(fontSize: 18 + inflater / 3, fontWeight: FontWeight.bold)),
                        subtitle: Text('v${packageInfo.version}', style: textStyle),
                      ),
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -3 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.phone_android, size: 28, color: colorScheme.onSecondary),
                        title: Text('Android app by Alexander Berridge', style: textStyle),
                        subtitle: Text('https://theberridge.com', style: linkStyle),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          analyticsService.logButtonTapped('about_alex');
                          context.read<UrlLauncher>().open(Uri.parse('https://theberridge.com'));
                        },
                      ),
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -3 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.phone_iphone, size: 28, color: colorScheme.onSecondary),
                        title: Text('iPhone version by Matt Whiting', style: textStyle),
                        subtitle: Text('http://mattwhiting.com', style: linkStyle),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          analyticsService.logButtonTapped('about_matt');
                          context.read<UrlLauncher>().open(Uri.parse('http://mattwhiting.com'));
                        },
                      ),
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -3 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.schedule, size: 28, color: colorScheme.onSecondary),
                        title: Text('Timetable view based on Clashfinder Pal by Matt Whiting', style: textStyle),
                        subtitle: Text('https://linktr.ee/cfpal', style: linkStyle),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          analyticsService.logButtonTapped('about_clashfinder');
                          context.read<UrlLauncher>().open(Uri.parse('https://linktr.ee/cfpal'));
                        },
                      ),
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -3 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.palette_outlined, size: 28, color: colorScheme.onSecondary),
                        title: Text('Illustrations by Clare McEwan', style: textStyle),
                        subtitle: Text('https://www.artistsmarquee.co.uk', style: linkStyle),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          analyticsService.logButtonTapped('about_clare');
                          context.read<UrlLauncher>().open(Uri.parse('https://www.artistsmarquee.co.uk/claremcewan'));
                        },
                      ),
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity(horizontal: -3 + inflater, vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.feedback_outlined, size: 28, color: colorScheme.onSecondary),
                        title: Text('Tell us if you like this app', style: textStyle),
                        subtitle: Text('Open a feedback form', style: linkStyle),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          analyticsService.logButtonTapped('about_feedback');
                          context.read<UrlLauncher>().open(Uri.parse('https://www.millroadwinterfair.org/app-feedback-form/'));
                        },
                      ),
                      Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 10, children: [
                        TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            analyticsService.logButtonTapped('about_licenses');
                            Navigator.of(dialogContext).pop();
                            showLicensePage(context: context);
                          },
                          child: Text('View licences', style: TextStyle(color: colorScheme.tertiary)),
                        ),
                        TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            analyticsService.logButtonTapped('about_close');
                            Navigator.of(dialogContext).pop();
                          },
                          child: Text('Close', style: TextStyle(color: colorScheme.tertiary)),
                        ),
                      ]),
                    ]),
                  )
                )
              );
          })
        );
      });
  }
}

Widget contactUsDialog(BuildContext theBuildContext, {required AnalyticsService analyticsService}) {
  final ScrollController emailDetailsDialogScrollController = ScrollController();
  return Dialog(
    insetPadding: EdgeInsets.all(10.0 + ((MediaQuery.of(theBuildContext).size.height.toInt() - 500) / 50).toInt()),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.clamp(300.0, 500.0);
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: EdgeInsets.all(16.0 + ((MediaQuery.of(theBuildContext).size.height.toInt() - 500) / 50).toInt()),
            child: Scrollbar(
              controller: emailDetailsDialogScrollController,
              thumbVisibility: Platform.isIOS ? false : true, // iOS has its own scrollbar style
              thickness: 4,
              radius: const Radius.circular(8),
              child: Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: SingleChildScrollView(
                  controller: emailDetailsDialogScrollController,
                  primary: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text('For general enquiries:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'info@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      const Text('If you would like to volunteer:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'volunteers@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      const Text('Enquiries regarding events or busking:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'events@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      const Text('Enquiries regarding vendors:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'stalls@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      const Text('Enquiries regarding the website:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'it@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      const Text('Enquiries regarding the app:', style: TextStyle(fontWeight: FontWeight.bold)),
                      _buildEmailLink(context, 'app@millroadwinterfair.org', analyticsService: analyticsService),
                      const SizedBox(height: 15),
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(
                                style: TextStyle(fontWeight: FontWeight.bold), text: 'For any important enquiries on the day of the Fair please phone '),
                            TextSpan(
                                text: '07486\u{00A0}398744',
                                style: const TextStyle(decoration: TextDecoration.underline, fontWeight: FontWeight.bold),
                                recognizer: TapGestureRecognizer()
                                  ..onTap = () async {
                                    HapticFeedback.lightImpact();
                                    analyticsService.logButtonTapped('contact_phone');
                                    final Uri phoneUri = Uri(scheme: 'tel', path: '07486 398744');
                                    final launcher = context.read<UrlLauncher>();
                                    if (await launcher.canOpen(phoneUri)) {
                                      await launcher.open(phoneUri);
                                    } else {
                                      throw Exception('Could not dial 07486 398744');
                                    }
                                  }),
                            const TextSpan(style: TextStyle(fontWeight: FontWeight.bold), text: '.'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 15),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            analyticsService.logButtonTapped('contact_close');
                            Navigator.pop(context);
                          },
                          child: Text(
                            'Close',
                            style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget _buildEmailLink(BuildContext context, String email, {required AnalyticsService analyticsService}) {
  return Semantics(
    button: true,
    label: 'Email $email',
    excludeSemantics: true,
    child: InkWell(
      onTap: () async {
        HapticFeedback.lightImpact();
        analyticsService.logButtonTapped('contact_email');
        final Uri mailUri = Uri(scheme: 'mailto', path: email);
        final launcher = context.read<UrlLauncher>();
        if (await launcher.canOpen(mailUri)) {
          await launcher.open(mailUri);
        } else {
          throw Exception('Could not launch email client');
        }
      },
      child: Text(
        email,
        style: const TextStyle(decoration: TextDecoration.underline),
      ),
    ),
  );
}

void showMiniPopup(BuildContext itemContext, GlobalKey? theKey, String theMessage,
    {required AnalyticsService analyticsService, Color? fgColour, Color? bgColour}) {
  fgColour ??= Theme.of(itemContext).colorScheme.secondary;
  bgColour ??= Theme.of(itemContext).colorScheme.onSecondary;

  removeMiniPopup();

  final overlay = Overlay.of(itemContext);
  final RenderBox box;
  if (theKey == null) {
    box = itemContext.findRenderObject() as RenderBox;
  } else {
    box = theKey.currentContext?.findRenderObject() as RenderBox;
  }
  final itemTopLeft = box.localToGlobal(Offset.zero);
  final itemSize = box.size;
  final screenWidth = MediaQuery.sizeOf(itemContext).width;
  final overlayW = min(max(theMessage.length / 0.25, 155.0), 230.0);
  final theStyle = TextStyle(fontSize: 14.0, decoration: TextDecoration.none, fontWeight: FontWeight.normal, color: fgColour);
  final overlayH = estimateTextHeight(text: theMessage, style: theStyle, maxWidth: overlayW, context: itemContext);
  const gap = 4.0;
  final theDuration = (theMessage.length / 25).toInt() + 2;

  // Prefer placing the box above the item, otherwise below.
  double desiredTop = itemTopLeft.dy - overlayH - gap - 8.0; // box padding
  if (desiredTop < MediaQuery.paddingOf(itemContext).top + 4) {
    desiredTop = itemTopLeft.dy + itemSize.height + gap;
  }
  // Horizontal: try to centre above the item
  double desiredLeft = itemTopLeft.dx + itemSize.width / 2 - overlayW / 2;
  if (desiredLeft < 4) desiredLeft = 4;
  if (desiredLeft + overlayW > screenWidth - 4) desiredLeft = screenWidth - overlayW - 4;
  _miniPopupOverlayEntry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: desiredLeft,
      top: desiredTop,
      child: Semantics(
        button: true,
        label: 'Dismiss message',
        child: GestureDetector(
          // since field may be clipped
          onTap: () {
            HapticFeedback.lightImpact();
            analyticsService.logButtonTapped('tooltip_dismiss');
            removeMiniPopup();
          },
          child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: overlayW, // wrapping boundary
          ),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: bgColour,
              borderRadius: BorderRadius.circular(4),
              boxShadow: [BoxShadow(color: bgColour!, blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Text(theMessage, softWrap: true, style: theStyle),
          ),
          ),
        ),
      ),
    ),
  );

  overlay.insert(_miniPopupOverlayEntry!);
  _miniPopupTimer = Timer(Duration(seconds: theDuration), () => removeMiniPopup());
}

void removeMiniPopup() {
  _miniPopupTimer?.cancel();
  _miniPopupTimer = null;
  if (_miniPopupOverlayEntry != null) {
    try {
      _miniPopupOverlayEntry!.remove();
    } catch (_) {}
    _miniPopupOverlayEntry = null;
  }
}

double estimateTextHeight({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required BuildContext context,
  int? maxLines,
}) {
  final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      strutStyle: StrutStyle.fromTextStyle(style))
    ..layout(maxWidth: maxWidth);
  return tp.size.height;
}

class PositionedEvent {
  final DateTime startTime;
  final DateTime endTime;
  final String location;
  final String name;
  final String subtitle;
  final String id;
  final bool cancelled;
  final String emoji;
  final String description;
  final LatLng latLng;
  final String imageURL;
  final bool brickAndMortar;
  final String email;
  final String website;
  final String phoneNumber;
  final bool isMusic;
  final String genericTerms;
  final int lane;
  double top;
  double height;
  double left;
  double width;
  PositionedEvent({
    required this.startTime,
    required this.endTime,
    required this.location,
    required this.name,
    required this.subtitle,
    required this.id,
    required this.cancelled,
    required this.emoji,
    required this.description,
    required this.latLng,
    required this.imageURL,
    required this.brickAndMortar,
    required this.email,
    required this.website,
    required this.phoneNumber,
    required this.isMusic,
    required this.genericTerms,
    required this.lane,
    required this.top,
    required this.height,
    required this.left,
    required this.width,
  });
}

LatLng stringToLatLng(String input) {
  // debugPrint('stringToLatLng called: input=$input');
  try {
    // Split the string into latitude and longitude
    final parts = input.split(',');
    if (parts.length != 2) {
      throw const FormatException('Input string is not in "latitude,longitude" format');
    }

    // Parse the latitude and longitude
    final latitude = double.parse(parts[0].trim());
    final longitude = double.parse(parts[1].trim());
    // debugPrint('Parsed LatLng: lat=$latitude, lng=$longitude');

    // Return the LatLng object
    return LatLng(latitude, longitude);
  } catch (e) {
    debugPrint('Error parsing LatLng: $e');
    throw Exception('Error parsing LatLng from string: $e');
  }
}

int asTheCrowFlies(LatLng origin, LatLng destination) {
  // debugPrint('asTheCrowFlies called: origin=$origin, destination=$destination');

  // Constant value for converting degrees to radians (π/180)
  const p = 0.017453292519943295;
  // Alias for the cosine function for easier usage in the formula
  const c = cos;

  // Haversine formula for calculating the central angle between two points on a sphere
  var a = 0.5 -
      c((destination.latitude - origin.latitude) * p) / 2 +
      c(origin.latitude * p) * c(destination.latitude * p) * (1 - c((destination.longitude - origin.longitude) * p)) / 2;

  // Why have a fudge factor? It's a UX thing
  // Estimating distances usings straight line routes means that the estimation is inevitably shorter than the actual walking route
  // Tapping 'Get Directions' for a destination that is supposedly 600 metres away and then seeing that it's actually 900 meters away feels bad
  // The fudge factor attempts to correct for these underestimations
  const fudgeFactor = 1.33;

  // Compute the great-circle distance in metres
  // Earth's radius is approximately 6,371 km (or 12,742 km for the diameter)
  // Multiply the central angle (in radians) by Earth's diameter and convert to metres
  // Apply the fudge factor (See above)
  // Round the figure to 0 decimal places
  var distanceMetres = (((12742 * asin(sqrt(a))) * 1000) * fudgeFactor).round();
  // debugPrint('Distance calculated: $distanceMetres metres');
  return distanceMetres;
}

String convertDistanceUnits(int distanceMetres, DistanceUnits preferredDistanceUnits) {
  // debugPrint('convertDistanceUnits called: distanceMetres=$distanceMetres, preferredDistanceUnits=$preferredDistanceUnits');
  String distanceToDestination = "Distance conversion error";

  if (preferredDistanceUnits == DistanceUnits.metric) {
    if (distanceMetres <= 999) {
      distanceToDestination = '${distanceMetres}m';
    } else {
      final distanceKilometresRounded = (distanceMetres / 1000).toStringAsFixed(2);
      distanceToDestination = '${distanceKilometresRounded}km';
    }
  } else if (preferredDistanceUnits == DistanceUnits.imperial) {
    if (distanceMetres <= 161) {
      final distanceFeetRounded = (distanceMetres * 3.28084).toStringAsFixed(0);
      distanceToDestination = '$distanceFeetRounded ft';
    } else {
      final distanceMilesRounded = (distanceMetres / 1609.34).toStringAsFixed(2);
      distanceToDestination = '$distanceMilesRounded miles';
    }
  } else if (preferredDistanceUnits == DistanceUnits.british) {
    if (distanceMetres < 403) {
      distanceToDestination = '${(distanceMetres / 10).round() * 10}m';
    } else {
      final quarterMiles = (distanceMetres / 1609.344 * 4).round();
      final miles = quarterMiles ~/ 4;
      final fraction = quarterMiles % 4;
      if (fraction == 0) {
        distanceToDestination = '$miles mile${(miles == 1) ? '' : 's'}';
      } else {
        final fractionText = switch (fraction) {
          1 => '¼',
          2 => '½',
          3 => '¾',
          _ => '',
        };
        distanceToDestination = '${(miles == 0) ? '' : miles}$fractionText mile${(miles >= 1) ? 's' : ''}';
      }
    }
  } else if (preferredDistanceUnits == DistanceUnits.walking) {
    final minutes = (distanceMetres / 70).round(); // 70m/min through busy shopping area
    distanceToDestination = '$minutes mins';
  } else if (preferredDistanceUnits == DistanceUnits.cambridge) {
    final puntLengths = (distanceMetres / 4).toStringAsFixed(0);
    distanceToDestination = '$puntLengths punts';
  }

  // debugPrint('Distance converted: $distanceToDestination');
  return distanceToDestination;
}

String formatTime(DateTime theTime) {
  return '${theTime.hour.toString().padLeft(2, '0')}:${theTime.minute.toString().padLeft(2, '0')}';
}

String formatTimeRange(DateTime startTime, DateTime endTime) {
  return '${formatTime(startTime)}–${formatTime(endTime)}';
}

void shareListing(
  String theTitle,
  String theLocation,
  String theStartTimeString,
  String theEndTimeString,
  BuildContext context, {
  bool cancelled = false,
  bool brickAndMortar = false,
}) async {
  debugPrint('shareEvent called with theEvent=$theTitle theLocation=$theLocation theStartTime=$theStartTimeString theEndTimeString=$theEndTimeString');
  final msgText = buildListingShareText(
    theTitle,
    theLocation,
    theStartTimeString,
    theEndTimeString,
    cancelled: cancelled,
    brickAndMortar: brickAndMortar,
  );
  final params = ShareParams(
    text: msgText,
  );
  try {
    await SharePlus.instance.share(params);
  } catch (e) {
    debugPrint('shareEvent error launching SharePlus::\n$e');
    if (context.mounted) {
      Fluttertoast.showToast(
        msg: 'Couldn’t launch share sheet. Please try again later',
        gravity: ToastGravity.CENTER,
        backgroundColor: Theme.of(context).colorScheme.primary,
        textColor: Colors.white,
        fontSize: 16,
        toastLength: Toast.LENGTH_LONG,
        timeInSecForIosWeb: 4,
      );
    }
  }
}

String buildListingShareText(
  String theTitle,
  String theLocation,
  String theStartTimeString,
  String theEndTimeString, {
  required bool cancelled,
  DateTime? currentTime,
  bool brickAndMortar = false,
}) {
  if (cancelled) {
    return '$theTitle at $theLocation has been cancelled and will not be appearing at $fairName.\nhttps://www.millroadwinterfair.org/';
  }

  // Incomplete timings cannot establish whether a listing is underway or over.
  // Share the known details without inventing times or attendance wording.
  final startTimeText = theStartTimeString.trim();
  final endTimeText = theEndTimeString.trim();
  if (startTimeText.isEmpty || endTimeText.isEmpty) {
    final timing = startTimeText.isNotEmpty
        ? '\nStarts at $startTimeText'
        : endTimeText.isNotEmpty
            ? '\nEnds at $endTimeText'
            : '';
    return '$theTitle at $theLocation, $fairName on ${formatFullDate(fairDate)}$timing\nhttps://www.millroadwinterfair.org/';
  }

  final now = currentTime ?? DateTime.now();
  final startTime = combineDateAndTime(theStartTimeString, fairDate);
  final endTime = combineDateAndTime(theEndTimeString, fairDate);
  final isItAnEvent = endTime.difference(startTime) < maxDurationToBeEvent;
  final double whenEventStart = startTime.difference(now).inMinutes / (24 * 60); // inDays is too imprecise
  final double whenEventEnd = endTime.difference(now).inMinutes / (24 * 60);
  String msgText = '';

  if (whenEventStart.abs() >= 1) {
    // not today
    msgText += 'On ';
    if (whenEventStart.abs() > 6) {
      msgText += '${formatFullDate(startTime)} ';
    } else {
      msgText += '${intl.DateFormat('EEEE').format(startTime)} ';
    }
  } else if (fairDate.difference(now).inMinutes > 0) {
    msgText += 'Tomorrow ';
  }

  if (!brickAndMortar && isItAnEvent && whenEventStart.abs() < 6) {
    msgText += '${msgText == '' ? 'At' : 'at'} ${formatTime(startTime)} ';
  }

  if (whenEventStart < 0 && whenEventEnd <= 0) {
    // in the past and finished
    msgText += 'I was ';
  } else if (whenEventStart < 0 && whenEventEnd > 0) {
    msgText += 'I am ';
  } else {
    if (msgText.isEmpty) msgText = 'Later today '; // day of Fair but non-event listing not yet started
    msgText += 'I’ll be ';
  }

  if (whenEventStart.abs() > 7) {
    msgText += 'at $theTitle';
  } else {
    msgText += 'at $theTitle at $theLocation';
  }
  msgText += ', $fairName\nhttps://www.millroadwinterfair.org/';
  return msgText;
}

DateTime combineDateAndTime(String theTime, DateTime theDate) {
  final parts = theTime.split(':');
  final hour = int.parse(parts[0]);
  final minute = int.parse(parts[1]);
  final result = DateTime(
    theDate.year,
    theDate.month,
    theDate.day,
    hour,
    minute,
  );
  return result;
}

String formatFullDate(DateTime date) {
  final dayName = intl.DateFormat('EEEE').format(date);
  final monthName = intl.DateFormat('MMMM').format(date);
  final day = date.day;
  final suffix = day >= 11 && day <= 13 ? 'th' : ['th', 'st', 'nd', 'rd', 'th', 'th', 'th', 'th', 'th', 'th'][day % 10];
  return '$dayName $monthName $day$suffix';
}

Future<void> toggleListingAlert(String listingID, int desiredNoticePeriod, BuildContext context) async {
  debugPrint('toggleListingAlert called for $listingID and desiredNoticePeriod=$desiredNoticePeriod');
  final colorScheme = Theme.of(context).colorScheme;
  if (settingsOpened) { // button previously tapped when alert permissions weren't given; maybe they are now
    alertsPermissionGranted = await requestAlertPermissions();
    settingsOpened = false;
  }
  if (!context.mounted) return;
  if (alertsPermissionGranted) {
    await setTheAlert(context, desiredNoticePeriod, listingID);
  } else {
    alertsPermissionGranted = await requestAlertPermissions();
    if (!alertsPermissionGranted) {
      settingsOpened = true;
      if (context.mounted) await showNoPermissionsDialog(context, colorScheme, 'To set reminders, you need to give this app permission to show alert notifications.');
    } else {
      if (!context.mounted) return;
      await setTheAlert(context, desiredNoticePeriod, listingID);
    }
  }
}

Future<void> showNoPermissionsDialog(BuildContext context, ColorScheme colorScheme, String theMessage) async {
  await showDialog<void>(context: context, builder: (BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(8), // margin from screen edges
      shape: RoundedRectangleBorder(side: BorderSide(color: colorScheme.onSecondary, width: 0.5), borderRadius: BorderRadius.circular(12)),
      backgroundColor: colorScheme.surfaceContainerLowest,
      shadowColor: colorScheme.surfaceDim,
      elevation: 3,
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.fromLTRB(0, 16, 4, 16),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          ListTile(
            visualDensity: const VisualDensity(horizontal: -2, vertical: 2),
            leading: const Icon(Icons.error, size: 36, color: Colors.red),
            title: Text('$theMessage\n\nTap Open Settings below to enable this, then tap Close when done.'),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 12, children: [
            TextButton(
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
              child: Text('Close', style: TextStyle(color: colorScheme.tertiary))
            ),
            TextButton(
              onPressed: () async {
                HapticFeedback.lightImpact();
                await openAppSettings();
              },
              child: Text('Open Settings', style: TextStyle(color: colorScheme.tertiary))
            ),
            const SizedBox(width: 8),
          ]),
        ]),
      ),
    );
  });
}


Future<void> setTheAlert(BuildContext context, int desiredNoticePeriod, String listingID) async {
  await alertsStore.removePastEventAlerts();  // also refreshes from shared prefs in case of snooze
  if (!context.mounted) return;
  final theListing = listings.firstWhereOrNull((l) => l['id'] == listingID);
  if (theListing == null) return;
  final existingAlert = alertsStore.alertSchedules.firstWhereOrNull((a) => a.listingId == listingID);
  if (existingAlert != null) {
    final theAlertId = existingAlert.id;
    debugPrint('setTheAlert removing and cancelling theAlertId=$theAlertId');
    alertsStore.removeAlertById(theAlertId);
    flutterLocalNotificationsPlugin.cancel(id: theAlertId);
    showToast(context, 'Alert for ${theListing['title']} has been cancelled.', false);
    alertsStore.saveAllEventAlerts();
    return;
  } else {
    final theListingStart = combineDateAndTime(theListing['startTime'], fairDate);
    String? categoryID;
    List<AndroidNotificationAction> androidNotificationActions;
    final now = DateTime.now();
    final timeToGo = theListingStart.difference(now).inMinutes;
    int theAlertNoticePeriod;
    if (timeToGo <= 0) {
      final theListingEnd = combineDateAndTime(theListing['endTime'], fairDate);
      final timeLeft = theListingEnd.difference(now).inMinutes;
      showToast(context, 'No alert set as ${theListing['title']} ${(timeLeft < 0) ? 'has finished' : 'is already underway'}.', true);
      return;
    } else if (timeToGo < desiredNoticePeriod) {
      theAlertNoticePeriod = max(timeToGo ~/ 1.5, 1); // arbitrary value if within desiredNoticePeriod of start
    } else {
      theAlertNoticePeriod = desiredNoticePeriod;
    }
    (categoryID, androidNotificationActions) = calculateAlertActionCategories(theAlertNoticePeriod);
    final newAlertId = await alertsStore.addAlert(listingID, theAlertNoticePeriod, true);
    final schedTime = theListingStart.subtract(Duration(minutes: theAlertNoticePeriod));
    flutterLocalNotificationsPlugin.zonedSchedule(
      id: newAlertId,
      title: fairName,
      body: (theAlertNoticePeriod > 0)
        ? '${theListing['title']} starting at ${theListing['location']} in $theAlertNoticePeriod minutes (${theListing['startTime']})'
        : '${theListing['title']} underway at ${theListing['location']} until ${theListing['endTime']}',
      payload: jsonEncode(alertsStore.alertSchedules.firstWhere((a) => a.id == newAlertId)),
      scheduledDate: tz.TZDateTime.from(schedTime, tz.local),//todo
      //scheduledDate: tz.TZDateTime.from(now.add(Duration(seconds: 3)), tz.local),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'org.millroadwinterfair.MRWFapp',
          'Event alerts',
          channelDescription: 'Mill Road Winter Fair event alerts',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
          actions: androidNotificationActions,
        ),
        iOS: DarwinNotificationDetails(
          threadIdentifier: 'org.millroadwinterfair.MRWFapp',
          categoryIdentifier: categoryID
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle
    );
    String theMessage = 'Alert for ${theListing['title']} has been scheduled for ${formatTime(schedTime)}';
    if (theListingStart.difference(DateTime.now()).inHours >= 24) theMessage += ' on ${formatFullDate(theListingStart)}';
    if (context.mounted) showToast(context, '$theMessage.', false);
    alertsStore.saveAllEventAlerts();
    debugPrint('setTheAlert scheduled new alert with ID $newAlertId in $theAlertNoticePeriod minutes at $schedTime with message “$theMessage”');
    return;
  }
}


void showToast(BuildContext theContext, String theMessage, bool isError) {
  Fluttertoast.showToast(
    msg: theMessage,
    gravity: ToastGravity.BOTTOM,
    backgroundColor: (isError) ? Theme.of(theContext).colorScheme.onError : Theme.of(theContext).colorScheme.primary,
    textColor: (isError) ? Theme.of(theContext).colorScheme.error : Colors.white,
    fontSize: 16,
    toastLength: Toast.LENGTH_SHORT,
    timeInSecForIosWeb: 2,
  );
}


// Function to determine if the event has ended based on endTime string
bool hasEventEnded(String endTime, DateTimeProvider dateTimeProvider) {
  try {
    final parts = endTime.split(':');
    final endHour = int.parse(parts[0]);
    final endMinute = parts.length > 1 ? int.parse(parts[1]) : 0;
    final endDateTime = DateTime(
      fairDate.year,
      fairDate.month,
      fairDate.day,
      endHour,
      endMinute,
    );
    return dateTimeProvider.now().isAfter(endDateTime);
  } catch (_) {
    return false; // default to not ended if parsing fails
  }
}


// Function to determine if the event is today
bool isItEventDay(DateTimeProvider dateTimeProvider) {
  return DateUtils.isSameDay(
    fairDate,
    dateTimeProvider.now(),
  );
}


class AdaptiveImageText extends StatefulWidget {
  const AdaptiveImageText({
    super.key,
    required this.imageUrl,
    required this.descriptionWidget,
  });

  final String imageUrl;
  final Widget descriptionWidget;

  @override
  State<AdaptiveImageText> createState() => _AdaptiveImageTextState();
}

class _AdaptiveImageTextState extends State<AdaptiveImageText> {
  static const double _inlineImageWidth = 160;
  static const double _maxImageHeight = 160;
  static const double _loadingImageHeight = 120;
  final Object _imageHeroTag = Object();

  Future<ui.Image>? _imageFuture;

  @override
  void initState() {
    super.initState();
    _imageFuture = _resolveImage(NetworkImage(widget.imageUrl));
  }

  @override
  void didUpdateWidget(covariant AdaptiveImageText oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.imageUrl != widget.imageUrl) {
      _imageFuture = _resolveImage(NetworkImage(widget.imageUrl));
    }
  }

  Future<ui.Image> _resolveImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        if (!completer.isCompleted) completer.complete(info.image);
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace ?? StackTrace.current);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ui.Image>(
      future: _imageFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _buildFallbackLayout(showErrorText: true);
        if (!snapshot.hasData) return _buildLoadingLayout();
        final image = snapshot.data!;
        final imageIsLandscape = image.width > (image.height * 1.2); // so nearly-square images still appear to the side, to waste less space
        return imageIsLandscape ? _buildVerticalLayout() : _buildHorizontalLayout();
      },
    );
  }

  Widget _buildFallbackLayout({bool showErrorText = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: widget.descriptionWidget),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _maxImageHeight),
          child: SizedBox(
            width: _inlineImageWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image, size: 32),
                if (showErrorText) const SizedBox(height: 4),
                if (showErrorText) const Text('Could not load image', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: widget.descriptionWidget),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _maxImageHeight),
          child: SizedBox(
            width: _inlineImageWidth,
            height: _loadingImageHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: widget.descriptionWidget),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _maxImageHeight),
          child: _buildImage(width: _inlineImageWidth),
        ),
      ],
    );
  }

  Widget _buildVerticalLayout() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentGeometry.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _maxImageHeight),
            child: _buildImage(),
          ),
        ),
        const SizedBox(height: 12),
        widget.descriptionWidget,
      ],
    );
  }

  Widget _buildImage({double? width}) {
    return SizedBox(
      width: width,
      child: GestureDetector(
        onTap: _openFullScreenImage,
        child: Hero(
          tag: _imageHeroTag,
          child: Image.network(
            widget.imageUrl,
            width: width,
            fit: BoxFit.contain,
            alignment: Alignment.center,
            errorBuilder: (context, error, stackTrace) {
              return const Icon(Icons.broken_image);
            },
          ),
        ),
      ),
    );
  }

  void _openFullScreenImage() {
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) => Scaffold(
          backgroundColor: Colors.black,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: Hero(
              tag: _imageHeroTag,
              child: SizedBox.expand(
                child: Image.network(
                  widget.imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) {
                    return const Icon(Icons.broken_image, color: Colors.white);
                  },
                ),
              ),
            ),
          ),
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) => child,
      ),
    );
  }
}


Future<void> ensureWidgetFullyVisible(GlobalKey key) async {
  final context = key.currentContext;
  if (context == null) return;
  if (isWidgetFullyVisible(context)) return;
  // First attempt with ensureVisible
  Scrollable.ensureVisible(
    context,
    alignment: 1.0,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeInOut,
  );
  // Let that animation finish
  await Future.delayed(const Duration(milliseconds: 160));
  if (!context.mounted) return;
  if (isWidgetFullyVisible(context)) return;
  // Still not fully visible -> manually adjust scroll offset
  final renderObject = context.findRenderObject();
  if (renderObject == null || renderObject is! RenderBox) return;
  final box = renderObject;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return;
  final scrollable = Scrollable.of(context);
  final position = scrollable.position;
  // Global offset of the box relative to the viewport
  final offsetInViewport = box.localToGlobal(Offset.zero, ancestor: viewport);
  final top = offsetInViewport.dy;
  final bottom = top + box.size.height;
  final viewportHeight = viewport.paintBounds.size.height;
  double targetScrollOffset = position.pixels;
  if (top < 0) {
    // Top is above viewport -> scroll up so top aligns with 0
    targetScrollOffset = position.pixels + top; // top is negative
  } else if (bottom > viewportHeight) {
    // Bottom is below viewport -> scroll down so bottom aligns with viewportHeight
    targetScrollOffset = position.pixels + (bottom - viewportHeight);
  } else {
    // Already fully inside vertically; nothing to do
    return;
  }
  // Clamp to valid scroll range
  targetScrollOffset = targetScrollOffset.clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if (targetScrollOffset == position.pixels) return;
  await position.animateTo(
    targetScrollOffset,
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeInOut,
  );
}

bool isWidgetFullyVisible(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject == null || renderObject is! RenderBox) return false;
  final box = renderObject;
  final viewport = RenderAbstractViewport.maybeOf(box);
  if (viewport == null) return false;
  final offset = box.localToGlobal(Offset.zero, ancestor: viewport);
  final size = box.size;
  final viewportSize = viewport.paintBounds.size;
  return offset.dy >= 0 &&
      offset.dy + size.height <= viewportSize.height &&
      offset.dx >= 0 &&
      offset.dx + size.width <= viewportSize.width;
}
